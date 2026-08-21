# 实验六：Terraform Backend 与 Remote State
## 团队协作基础

---

## 🎯 实验目标

完成本实验后，你将能够：

1. **理解 Backend 的本质** — State 文件存储在哪里、由谁管理
2. **配置 `local` Backend** — 将 state 输出到指定路径（本地模拟远端存储）
3. **掌握 `terraform_remote_state`** — 在独立配置之间安全共享输出值
4. **理解层级化基础设施架构** — 网络层 → 应用层的依赖模式
5. **了解真实团队协作的 Backend 选型** — S3、Azure Blob、GCS 配置参考

---

## 🏗️ 实验架构

本实验模拟一个真实团队场景：**基础设施团队**管理网络层，**应用团队**消费网络层输出并部署应用。两个团队拥有各自独立的 State 文件，可以独立操作，互不阻塞。

```
lab06-remote-state/
│
├── network/                     ← 基础设施团队负责
│   ├── providers.tf             #   backend "local" → shared-state/network.tfstate
│   ├── variables.tf
│   ├── main.tf                  #   创建 VPC、子网配置（random_id + random_integer）
│   ├── outputs.tf               #   导出 vpc_id, subnet_ids, environment ...
│   └── terraform.tfvars
│
├── app/                         ← 应用团队负责
│   ├── providers.tf             #   backend "local" → shared-state/app.tfstate
│   ├── variables.tf
│   ├── main.tf                  #   🔑 data "terraform_remote_state" "network" { ... }
│   ├── outputs.tf
│   └── terraform.tfvars
│
└── shared-state/                ← 模拟「远端存储桶」(S3 / Azure Blob / GCS)
    ├── network.tfstate          #   网络层 State（apply 后生成）
    ├── app.tfstate              #   应用层 State（apply 后生成）
    ├── network-manifest.txt     #   可读的网络清单
    └── app-manifest.txt         #   可读的部署清单
```

### 信息流向

```
network/main.tf
  └── random_id / random_integer
        └── locals (vpc_id, subnet_configs)
              └── outputs.tf  ──写入──▶  shared-state/network.tfstate
                                                    │
                                                    ▼
                              data "terraform_remote_state" "network"
                                                    │
                                                    ▼
                                        app/main.tf
                                          └── locals (vpc_id, subnet_ids ...)
                                                └── outputs.tf  ──写入──▶  shared-state/app.tfstate
```

---

## 📚 核心概念

### 1. 什么是 Backend？

Backend 决定两件事：**State 文件存储在哪里**，以及**读写和加锁操作如何执行**。

| Backend 类型 | 适用场景 | State 位置 | 内置锁 |
|---|---|---|---|
| `local`（默认）| 个人学习、单机 CI | 本地磁盘 | 文件锁 |
| `s3`（AWS）| AWS 团队 | S3 桶 + DynamoDB | DynamoDB 条件写 |
| `azurerm` | Azure 团队 | Azure Blob Storage | Blob 租约 |
| `gcs`（GCP）| GCP 团队 | GCS 桶 | GCS 对象锁 |
| `http` | 自托管平台 | 自定义 REST API | 可选 |

> ⚠️ **关键原则**：生产环境绝不使用默认的 `local` backend。State 文件包含明文敏感信息（密码、证书、访问密钥），必须集中存储、加密、并做访问审计。

### 2. State 文件的本质

State 文件是 Terraform 的「记忆」，以 JSON 格式记录：

- 哪些资源已被创建（及其在云平台上的真实 ID）
- 资源的当前属性快照（与 `plan` 时做 diff 的基准）
- 资源之间的依赖图
- Provider 元数据和版本锁

没有 State，Terraform 就不知道哪些云资源是「自己管」的，每次 `plan` 都会尝试重新创建所有资源。

### 3. terraform_remote_state：跨配置读取 State

```hcl
# app/main.tf
data "terraform_remote_state" "network" {
  backend = "local"          # 与网络层的 backend 类型一致
  config = {
    path = "../shared-state/network.tfstate"   # 指向网络层写入的 state 文件
  }
}

# 通过 .outputs.<key> 访问网络层导出的值
locals {
  vpc_id     = data.terraform_remote_state.network.outputs.vpc_id
  subnet_ids = data.terraform_remote_state.network.outputs.subnet_ids
}
```

`terraform_remote_state` 只能读取**另一个配置的 outputs**，不能直接读取其 resource 的属性。这是一种**有意为之的封装**：消费方只需要知道接口（outputs），不需要关心实现细节（如何创建 VPC）。

### 4. State 锁（State Locking）

当 `terraform apply` 运行时，Terraform 会对 State 加锁，防止并发修改导致数据损坏：

- **local backend**：在同目录创建 `.terraform.tfstate.lock.info` 文件
- **s3 backend**：在指定的 DynamoDB 表写入一条锁记录
- **azurerm backend**：对 Blob 对象申请「租约」（Lease）

如果某次 apply 意外中断导致锁未释放，可以用 `terraform force-unlock <LOCK_ID>` 手动解锁。

---

## 🚀 操作步骤

### 第一步：初始化两个工作目录

```bash
# 分别进入两个配置目录执行 init
cd lab06-remote-state/network
terraform init

cd ../app
terraform init
```

`terraform init` 会：
1. 读取 `providers.tf` 中的 `backend` 块，初始化 State 后端
2. 下载 `required_providers` 中声明的 Provider 插件
3. 创建 `.terraform/` 目录和 `.terraform.lock.hcl` 版本锁文件

---

### 第二步：部署网络层

```bash
cd lab06-remote-state/network

terraform plan    # 查看执行计划，确认将要创建的资源
terraform apply   # 执行，输入 yes 确认
```

**预期输出（值随机生成，每次不同）：**

```
Outputs:

  availability_zones  = ["az-1", "az-2", "az-3"]
  environment         = "dev"
  project_name        = "acme-platform"
  subnet_cidrs        = ["10.142.0.0/24", "10.87.0.0/24", "10.203.0.0/24"]
  subnet_ids          = ["subnet-az-1-142", "subnet-az-2-87", "subnet-az-3-203"]
  vpc_id              = "vpc-a3f1b2c0"
```

**验证 State 文件已生成：**

```bash
# 查看 State 文件（注意 outputs 字段）
cat ../shared-state/network.tfstate

# 查看可读清单
cat ../shared-state/network-manifest.txt
```

你会在 `network.tfstate` 的 JSON 中看到 `"outputs"` 字段，这正是 `terraform_remote_state` 读取的数据来源。

---

### 第三步：部署应用层

```bash
cd lab06-remote-state/app

terraform plan    # 注意：plan 时会实时读取 network.tfstate
terraform apply
```

Terraform 会在初始化 data source 阶段从 `../shared-state/network.tfstate` 读取网络层 outputs，并将其注入到应用层资源的计算中。

**预期输出：**

```
Outputs:

  app_name                = "payment-service"
  app_version             = "1.0.0"
  deployed_instances      = ["inst-a1b2c3", "inst-d4e5f6"]
  environment_from_network = "dev"
  instance_placements     = [
    { instance = "inst-a1b2c3", replica = 1, subnet = "subnet-az-1-142" },
    { instance = "inst-d4e5f6", replica = 2, subnet = "subnet-az-2-87" },
  ]
  subnet_ids_from_network = ["subnet-az-1-142", "subnet-az-2-87", "subnet-az-3-203"]
  vpc_id_from_network     = "vpc-a3f1b2c0"
```

**关键验证：** `vpc_id_from_network` 的值应与网络层输出的 `vpc_id` **完全一致**。

---

### 第四步：观察双层 State 分离

```bash
ls -la lab06-remote-state/shared-state/
```

你将看到两个独立的 State 文件：

```
network.tfstate      ← 基础设施团队管理（包含 vpc_id、subnet 等）
app.tfstate          ← 应用团队管理（包含实例 ID 等）
network-manifest.txt
app-manifest.txt
```

两个 State 互不干扰。基础设施团队可以独立 `terraform apply`，应用团队的 State 不会被影响。

---

### 第五步：思考实验 — 上游变更如何传播？

修改网络层配置，观察变更如何影响应用层：

```bash
# 1. 修改网络层 tfvars，新增一个可用区
cd lab06-remote-state/network
# 编辑 terraform.tfvars，将 availability_zones 改为 4 个
# availability_zones = ["az-1", "az-2", "az-3", "az-4"]

terraform apply   # 网络层新增第 4 个子网，重新写入 network.tfstate

# 2. 应用层无需任何修改 — 下次 apply 自动感知
cd ../app
terraform plan    # 注意：plan 输出中 subnet_ids 已变为 4 个
terraform apply   # 应用层副本可分配到新子网
```

> 💡 **关键洞察**：`terraform_remote_state` 在每次 `plan/apply` 时都**实时读取**最新的 State 文件，不做缓存。上游变更在下游下一次 apply 时自动生效，无需手动同步。

---

## 🔍 知识要点解析

### Q1：为什么不直接在应用层变量里写死 VPC ID？

```hcl
# ❌ 反模式：硬编码基础设施 ID
locals {
  vpc_id = "vpc-abc12345"
}
```

硬编码的问题：
- 每次重建环境（dev / staging / prod）都要手动更新，容易漏改
- 无法追踪依赖关系，删除网络层时不会有任何警告
- 配置分散在多个文件，审计困难

```hcl
# ✅ 正确做法：通过 Remote State 动态获取
data "terraform_remote_state" "network" { ... }
locals {
  vpc_id = data.terraform_remote_state.network.outputs.vpc_id
}
```

### Q2：Backend 配置可以使用变量吗？

**不可以**。Backend 配置在 Terraform 解析配置文件时最先执行，此时变量系统尚未初始化：

```hcl
# ❌ 这会报错：Variables not allowed
terraform {
  backend "s3" {
    bucket = var.state_bucket
  }
}
```

解决方案是**部分初始化（Partial Configuration）**，在 `init` 时通过参数传入：

```bash
terraform init -backend-config="bucket=my-tfstate-prod" \
               -backend-config="key=prod/network/terraform.tfstate"
```

或将 backend 参数写入独立的 `.hcl` 文件按环境分别维护：

```bash
terraform init -backend-config=backends/prod.hcl
```

### Q3：State 文件应该提交到 Git 吗？

**绝对不要**。原因：

- State 文件以**明文**存储所有资源属性，包括密码、私钥、访问令牌
- 即使资源被销毁，历史 commit 中的 State 仍可被检索

在 `.gitignore` 中务必添加：

```
# Terraform State
*.tfstate
*.tfstate.*
.terraform/
.terraform.lock.hcl   # 可按团队规范决定是否提交此文件
```

### Q4：`terraform_remote_state` vs. 直接共享变量文件有什么区别？

| 方式 | 优点 | 缺点 |
|---|---|---|
| `terraform_remote_state` | 动态读取、有变更追踪、强类型 | 依赖 State 文件路径 |
| 共享 `.tfvars` 文件 | 简单直接 | 静态、需手动同步、无依赖追踪 |
| SSM Parameter Store / Consul | 解耦彻底、动态、多语言可读 | 需要额外基础设施 |

团队规模越大，越应该使用 `terraform_remote_state` 或外部参数存储来管理跨层依赖。

---

## ☁️ 真实环境 Backend 配置参考

将本实验中的 `backend "local"` 替换为以下配置即可对接真实云存储：

### AWS S3 + DynamoDB（最常见）

```hcl
terraform {
  backend "s3" {
    bucket         = "my-company-tfstate"
    key            = "prod/network/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true                        # 服务端加密
    dynamodb_table = "terraform-state-lock"      # 分布式锁表
  }
}
```

### Azure Blob Storage

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate"
    storage_account_name = "acmecorpstate"
    container_name       = "tfstate"
    key                  = "prod/network/terraform.tfstate"
  }
}
```

### Google Cloud Storage

```hcl
terraform {
  backend "gcs" {
    bucket = "my-company-tfstate"
    prefix = "prod/network"
  }
}
```

### 跨配置引用（`terraform_remote_state` 适配远端 Backend）

```hcl
data "terraform_remote_state" "network" {
  backend = "s3"
  config = {
    bucket = "my-company-tfstate"
    key    = "prod/network/terraform.tfstate"
    region = "us-east-1"
  }
}
```

---

## ✅ 实验检查清单

- [ ] `network/` 成功 `terraform apply`，`shared-state/network.tfstate` 已生成
- [ ] `app/` 成功 `terraform apply`，`shared-state/app.tfstate` 已生成
- [ ] `app-manifest.txt` 中的 VPC ID 与网络层 outputs 的 `vpc_id` 完全一致
- [ ] 能够解释：为什么 `terraform_remote_state` 只能访问 `outputs` 而非任意属性
- [ ] 能够解释：为什么 Backend 配置中不允许使用变量
- [ ] 能够说明：State 文件不应提交到版本控制的原因
- [ ] 了解至少一种云端 Backend 的配置方式（S3 / Azure / GCS）

---

## 🔧 企业级 State 管理：state mv 与 import

学完 Backend 和 Remote State，下一个必掌握的运维技能是**State 的重构与修复**。不需要在本实验中动手，但面试和真实迁移项目中这两个命令极为常见。

### terraform state mv — 重构时保持资源连续性

**场景：** 你把 `main.tf` 中的裸资源挪进了 Module，或者给资源改了名字。如果直接 apply，Terraform 会认为旧资源被删除、新资源需要创建，导致**真实云资源被销毁重建**。

`terraform state mv` 只修改 State，不触碰真实资源：

```bash
# 场景1：裸资源改名（重构前 → 重构后）
terraform state mv \
  'aws_instance.web' \
  'aws_instance.app_server'

# 场景2：将裸资源移入 Module
terraform state mv \
  'aws_instance.web' \
  'module.web_server.aws_instance.this'

# 场景3：跨 State 文件迁移（-state 和 -state-out 指定来源/目标）
terraform state mv \
  -state=old-team.tfstate \
  -state-out=new-team.tfstate \
  'module.network.aws_vpc.main' \
  'module.network.aws_vpc.main'
```

操作前后验证：
```bash
terraform state list          # 确认资源已重命名
terraform plan                # 必须是 "No changes" 才说明迁移成功
```

> ⚠️ `state mv` 执行前先手动备份 state：`cp terraform.tfstate terraform.tfstate.bak`

---

### terraform import — 将已有云资源纳入 Terraform 管理

**场景：** 团队早期手动在 Console 创建了资源（VPC、RDS、安全组……），现在要用 Terraform 接管，但不能删除重建。

#### 方式一：命令行 import（Terraform < 1.5，经典方式）

```bash
# 格式：terraform import <resource_address> <cloud_resource_id>
terraform import aws_s3_bucket.tfstate my-existing-bucket-name
terraform import aws_vpc.main vpc-0abc12345def67890
terraform import aws_instance.web i-0123456789abcdef0
```

Import 后执行 `terraform plan`——如果 plan 显示 drift（配置与实际有差异），说明 `.tf` 文件需要补全属性。

#### 方式二：import 块（Terraform >= 1.5，推荐）

```hcl
# main.tf 中直接声明 import 意图，可审查、可 PR
import {
  to = aws_s3_bucket.tfstate
  id = "my-existing-bucket-name"
}

resource "aws_s3_bucket" "tfstate" {
  bucket = "my-existing-bucket-name"
}
```

```bash
terraform plan    # plan 阶段就能看到 import 操作，可提前 review
terraform apply   # import 后 plan 结果为 "No changes" 表示配置完整
```

import 块的优点：import 操作被纳入代码审查，可以在 PR 中讨论，并且 apply 后 import 块可以安全删除。

---

### 迁移全流程速查

```
手动资源 ──import──▶ 纳入 State
                          │
                     terraform plan
                     （修正 drift）
                          │
                     裸资源重构入 module
                          │
                    state mv（保持资源连续）
                          │
                     terraform plan
                     （必须 No changes）
```

---

## 🧹 清理资源

销毁顺序与部署顺序相反 — 先销毁依赖方（app），再销毁被依赖方（network）：

```bash
# 第一步：销毁应用层
cd lab06-remote-state/app
terraform destroy

# 第二步：销毁网络层
cd ../network
terraform destroy
```

> 如果先销毁 network 层，app 层的 `terraform_remote_state` 数据源将无法读取 State，`destroy` 时会报错。

---


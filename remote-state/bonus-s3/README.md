# 实验六 Bonus：AWS S3 Backend + DynamoDB 分布式锁
## 真实生产级 State 管理（Tokyo Region）

---

## 🎯 目标

- 用 Terraform 本身（bootstrap）创建 S3 桶和 DynamoDB 锁表
- 将 network 层迁移到 s3 backend，state 实际写入 AWS **ap-northeast-1（东京）**
- **动手复现** `Error acquiring the state lock` ——面试中最常被问到的团队协作问题
- 用 AWS CLI 验证三层安全机制，为 GitHub 提供截图证据

---

## ⚙️ 前置条件

```bash
# EC2 工作目录
cd /home/ec2-user/tf-pro/demo6

# 1. 确认 AWS 身份（使用 EC2 Instance Role 或已配置的 Profile）
aws sts get-caller-identity
# 预期：输出 UserId / Account / Arn

# 2. 确认 Region 已设置（或在每条命令加 --region ap-northeast-1）
export AWS_DEFAULT_REGION=ap-northeast-1

# 3. 确认 Terraform >= 1.5
terraform version
```

---

## 🏗️ 目录结构

```
/home/ec2-user/tf-pro/demo6/
└── bonus-s3/
    ├── backend.hcl.example   ← 模板，bootstrap 后复制并填入实际值
    ├── lock-demo.sh          ← 自动化并发锁演示脚本
    ├── 00-bootstrap/         ← Step 0：创建 S3 + DynamoDB（local backend）
    │   ├── providers.tf
    │   ├── variables.tf      ← 填写 state_bucket_suffix（用 Account ID）
    │   ├── main.tf           ← S3（版本控制 + AES256 加密）+ DynamoDB 锁表
    │   └── outputs.tf        ← 输出完整的 terraform init 命令
    └── network/              ← Step 1：正式配置，s3 backend Partial Config
        ├── providers.tf      ← backend "s3" {}
        ├── variables.tf
        ├── main.tf
        ├── outputs.tf
        └── terraform.tfvars
```

---

## 🚀 操作步骤

### Step 0：Bootstrap — 创建 S3 桶和 DynamoDB 锁表

```bash
cd /home/ec2-user/tf-pro/demo6/bonus-s3/00-bootstrap
```

创建 `terraform.tfvars`，填入你的 AWS Account ID 作为桶名后缀（保证全球唯一）：

```hcl
# 00-bootstrap/terraform.tfvars
aws_region          = "ap-northeast-1"
project_name        = "acme-platform"
state_bucket_suffix = "123456789012"   # ← 替换为你的 AWS Account ID
```

```bash
terraform init
terraform apply
```

**预期输出：**

```
Outputs:

  aws_region           = "ap-northeast-1"
  dynamodb_table_name  = "terraform-lock-acme-platform"
  network_init_command = <<-EOT
      terraform init \
        -backend-config="bucket=terraform-state-acme-platform-123456789012" \
        -backend-config="key=lab06/network/terraform.tfstate" \
        -backend-config="region=ap-northeast-1" \
        -backend-config="dynamodb_table=terraform-lock-acme-platform" \
        -backend-config="encrypt=true"
    EOT
  state_bucket_name    = "terraform-state-acme-platform-123456789012"
```

> 💡 Bootstrap 使用 `local` backend（state 存于 `shared-state/bootstrap.tfstate`），解决了「先有鸡还是先有蛋」的问题：S3 桶不存在时，只有 local 可用。

---

### Step 1：准备 backend.hcl

```bash
cd /home/ec2-user/tf-pro/demo6/bonus-s3

# 复制模板
cp backend.hcl.example backend.hcl

# 用 bootstrap 输出的实际值填入以下两行
# bucket         = "terraform-state-acme-platform-123456789012"
# dynamodb_table = "terraform-lock-acme-platform"
vim backend.hcl
```

`backend.hcl` 已在 `.gitignore` 中排除，不会上传 GitHub（含 Account ID，不应硬编码入库）。

---

### Step 2：初始化 network 层（切换到 S3 backend）

```bash
cd /home/ec2-user/tf-pro/demo6/bonus-s3/network

terraform init -backend-config=../backend.hcl
```

初始化成功时确认信息：

```
Initializing the backend...

Successfully configured the backend "s3"!
Terraform will automatically use this backend unless the backend
configuration changes.
```

---

### Step 3：Apply — State 写入 S3

```bash
terraform apply
```

Apply 期间在另一个终端查看 DynamoDB 锁（`terraform-lock-acme-platform`）：

```bash
aws dynamodb scan \
  --table-name terraform-lock-acme-platform \
  --region ap-northeast-1
```

可见一条 `LockID` 记录，`Info` 字段含 `"Operation":"OperationTypeApply"`。Apply 完成后自动删除。

---

### Step 4：并发锁演示 🔒

#### 方式 A：自动脚本（推荐截图）

```bash
cd /home/ec2-user/tf-pro/demo6/bonus-s3
bash lock-demo.sh
```

脚本在后台启动 Terminal A 的 apply，2 秒后 Terminal B 立刻以 `-lock-timeout=0s` 尝试 apply，必然报错。

#### 方式 B：手动两个 SSH 终端

**Terminal A（先执行）：**
```bash
cd /home/ec2-user/tf-pro/demo6/bonus-s3/network
terraform apply -lock-timeout=120s
```

**Terminal B（A 运行时立刻执行）：**
```bash
cd /home/ec2-user/tf-pro/demo6/bonus-s3/network
terraform apply -lock-timeout=0s
```

**Terminal B 预期输出（用于截图）：**

```
╷
│ Error: Error acquiring the state lock
│
│ Error message: ConditionalCheckFailedException: The conditional request
│ failed
│ Lock Info:
│   ID:        a1b2c3d4-e5f6-7890-abcd-ef1234567890
│   Path:      terraform-state-acme-platform-123456789012/lab06/network/terraform.tfstate
│   Operation: OperationTypeApply
│   Who:       ec2-user@ip-10-0-x-x
│   Version:   1.9.0
│   Created:   2026-08-09 02:38:57 +0000 UTC
│
│ Terraform acquires a state lock to protect the state from being written
│ by multiple users at the same time. Please resolve the issue above and
│ try again. For most commands, you can disable locking with the
│ "-lock=false" flag, but this is not recommended.
╵
```

> 🎯 **这就是你在简历上写「实现了基于 DynamoDB 的分布式 State 锁，防止并发写入」的实际证据。**

---

### Step 5：强制解锁（模拟进程崩溃）

apply 意外中断时锁不会自动释放，需手动解锁：

```bash
# LOCK_ID 来自上方报错输出
terraform force-unlock a1b2c3d4-e5f6-7890-abcd-ef1234567890
```

> ⚠️ 生产环境执行前务必确认无其他 apply 正在运行，否则可能损坏 State。

---

### Step 6：验证 S3 版本历史

每次 apply 都保留历史 State，可回滚：

```bash
aws s3api list-object-versions \
  --bucket terraform-state-acme-platform-123456789012 \
  --prefix lab06/network/terraform.tfstate \
  --region ap-northeast-1 \
  --query 'Versions[*].{VersionId:VersionId,LastModified:LastModified}'
```

---

## 📸 GitHub 截图指引

以下三张截图放入 GitHub README，直接证明你掌握了生产级 State 管理：

### 截图1：S3 State 文件存在

```bash
aws s3 ls s3://terraform-state-acme-platform-123456789012/lab06/network/ \
  --region ap-northeast-1
```

期望看到：`terraform.tfstate` 文件及其大小和时间戳。
对应 AWS Console 路径：S3 → `terraform-state-acme-platform-<ACCOUNT>` → `lab06/network/terraform.tfstate`

### 截图2：DynamoDB 锁记录（apply 期间）

在 apply 运行时执行：

```bash
aws dynamodb scan \
  --table-name terraform-lock-acme-platform \
  --region ap-northeast-1 \
  --output table
```

期望看到含 `LockID` 和 `OperationTypeApply` 的记录。
对应 AWS Console 路径：DynamoDB → `terraform-lock-acme-platform` → 浏览表项目

### 截图3：并发锁冲突报错

运行 `lock-demo.sh` 或手动两个终端，截取 Terminal B 的完整报错：

```
Error: Error acquiring the state lock
...ConditionalCheckFailedException...
Operation: OperationTypeApply
```

### 截图4（加分）：S3 版本控制历史

```bash
aws s3api list-object-versions \
  --bucket terraform-state-acme-platform-123456789012 \
  --prefix lab06/network/terraform.tfstate \
  --region ap-northeast-1 \
  --query 'Versions[*].{Ver:VersionId,Time:LastModified}' \
  --output table
```

期望看到多个版本，证明每次 apply 都保留历史。

---

## 🧹 清理资源（避免产生费用）

```bash
# 1. 先销毁 network 层
cd /home/ec2-user/tf-pro/demo6/bonus-s3/network
terraform destroy

# 2. 再销毁 Bootstrap（删除 S3 桶和 DynamoDB 表）
cd /home/ec2-user/tf-pro/demo6/bonus-s3/00-bootstrap
terraform destroy
# S3 桶设置了 force_destroy = true，可直接删除非空桶
```

> DynamoDB PAY_PER_REQUEST + S3 Tokyo 的实验费用通常 < ¥2，用完即清理。

---

## 📋 面试要点汇总

**"你们团队怎么管理 Terraform State？"**
> "我们用 AWS S3（东京 Region）集中存储 State，安全上有三层：① S3 版本控制，每次 apply 保留历史 State 可回滚；② AES256 服务端加密，静态数据受保护；③ DynamoDB 分布式锁，`ConditionalCheckFailed` 防止并发写入损坏 State。我在 EC2 上搭建了完整 Demo，可以复现 `Error acquiring the state lock` 的报错，还能用 `terraform force-unlock` 演示崩溃恢复。"

**"Backend 配置为什么不能用变量？"**
> "Backend 初始化在变量系统加载之前执行，Terraform 直接报错。我们用 Partial Configuration——`providers.tf` 中只写空的 `backend "s3" {}`，通过 `terraform init -backend-config=backend.hcl` 按环境注入不同的 bucket/key。`backend.hcl` 包含 Account ID，加入 `.gitignore` 不上传代码库。"

**"DynamoDB 锁表为什么要含项目名？"**
> "同一个 AWS 账号下可能跑多个 Terraform 项目，表名只叫 `terraform-lock` 会冲突。加上项目名后，`terraform-lock-acme-platform` 与 `terraform-lock-other-project` 各自独立，互不干扰。"


# 实验五：Terraform Data Sources 与 Resource Dependencies——自动发现与资源联动

## 🎯 实验目标

完成本实验后，你将能够深刻理解并掌握：

- **Data Source vs Resource 的本质区别**：查询 vs 创建，零副作用 vs 真实变更
- **常用 AWS Data Sources**：`aws_ami`、`aws_vpc`、`aws_caller_identity`、`aws_availability_zones`
- **Data Source 进入 State 的特殊行为**：进入 State ≠ 被 Terraform 管理，这是最容易混淆的点
- **隐式依赖（Implicit Dependency）**：引用即依赖，Terraform 自动感知执行顺序
- **显式依赖（depends_on）**：没有引用关系时如何声明逻辑依赖
- **完整联动链路**：Data Source → Security Group → EC2，从"自动发现"到"资源创建"的全流程

---

## 🧠 核心知识点

### 1. Data Source vs Resource 的本质区别

| 维度 | Resource | Data Source |
|------|----------|-------------|
| 声明方式 | `resource "aws_vpc" "x" {}` | `data "aws_vpc" "x" {}` |
| Terraform 行为 | 创建、更新、销毁 | 只读取，不干预 |
| 对 AWS 的影响 | 产生真实的基础设施变化 | 零副作用，只查询 |
| State 里的标识 | `aws_vpc.x` | `data.aws_vpc.x` |
| 类比 | 买一辆车 | 查公交路线 |

**Data Source 解决的核心问题**：有些东西不应该由 Terraform 创建，但 Terraform 需要知道它的属性。例如：

- AMI ID 因 Region 而异，硬编码会在换 Region 时直接报错
- 已有的 Default VPC 不应该被 Terraform 重新创建，但新建的 SG 需要知道它的 ID
- AWS 账号 ID 应该动态获取，而不是写死在代码里

### 2. 两种资源依赖方式

**隐式依赖（Implicit Dependency）** — 引用即依赖，Terraform 自动感知：

```hcl
resource "aws_security_group" "demo" {
  vpc_id = data.aws_vpc.default.id  # 引用了 data source，自动建立依赖
}
```

Terraform 看到这个引用，自动确保先查询 `data.aws_vpc.default`，再创建 SG。不需要你显式声明顺序。

**显式依赖（Explicit Dependency）** — 没有引用关系，但逻辑上必须先后执行：

```hcl
resource "aws_instance" "demo" {
  depends_on = [aws_s3_bucket.config]  # EC2 不引用 S3 的任何属性，但必须等 S3 建好
}
```

### 3. Data Source 进入 State 的特殊行为（最容易混淆的点）

Data Source 不创建资源，但查询结果会被记录进 `terraform.tfstate`。

执行 `terraform state list` 你会同时看到两类条目：

```
data.aws_ami.amazon_linux    ← data source，Terraform 不管理它
data.aws_vpc.default              ← data source，Terraform 不管理它
aws_security_group.demo           ← resource，Terraform 管理它
aws_instance.demo                 ← resource，Terraform 管理它
```

**为什么 data source 要进 State？** 因为 Terraform 需要在下次 plan 时判断"上次查到的 AMI 和这次查到的是不是同一个"。如果 AMI 更新了，EC2 就需要重建。State 里的 data source 条目是查询缓存，不是资源清单。

**关键结论**：`terraform destroy` 不会删除 data source 对应的 AWS 资源，因为 Terraform 从来没有创建它们。

---

## 🛠️ 实验演练

### 📂 实验工作目录

本实验统一在 EC2 实例上以下路径进行：

```bash
mkdir -p /home/ec2-user/tf-pro/demo5
cd /home/ec2-user/tf-pro/demo5
```

后续所有命令，默认都在 `/home/ec2-user/tf-pro/demo5` 这个目录下执行。

### 📂 实验目录结构

```
/home/ec2-user/tf-pro/demo5/
├── main.tf          # resource 定义（SG、EC2、S3）
├── data.tf          # 所有 data source 集中在这里
├── variables.tf     # 变量定义
├── outputs.tf       # 输出
└── environments/
    └── dev.tfvars
```

> **为什么把 data source 单独放进 `data.tf`？**
> 这是工程惯例，不是语法要求。把"查询"和"创建"分文件，可以一眼区分哪些资源是 Terraform 管理的、哪些是外部已有的。对应实验四里 Root Module 负责编排、Child Module 负责实现的分层思想——`data.tf` 负责"环境发现"，`main.tf` 负责"资源创建"，职责清晰。

> **📌 企业级目录结构参考（从实验五开始建立这个习惯）：**
>
> 随着项目越来越复杂，推荐把 `main.tf` 里的 provider 和版本约束进一步拆分：
>
> ```
> terraform-project/
> ├── versions.tf      # terraform {} 块：required_version + required_providers
> ├── providers.tf     # provider "aws" {} 配置
> ├── variables.tf     # 变量定义
> ├── locals.tf        # locals {} 块：派生值、拼接字符串
> ├── data.tf          # 所有 data source
> ├── main.tf          # 主要 resource
> ├── outputs.tf       # 输出
> └── environments/
>     ├── dev.tfvars
>     └── prod.tfvars
> ```
>
> 这个结构让每个文件只做一件事，团队成员打开任何一个文件都能立刻知道里面有什么。本实验的 demo5 用简化版即可，但在实验九的 hospital-management-platform 里会完整采用这套结构。

---

## 阶段一：认识 Data Source——查询而不创建

### ① 创建目录结构

```bash
cd /home/ec2-user/tf-pro/demo5
mkdir -p environments
```

### ② 编写 `data.tf`

```hcl
# 查询当前账号信息（不需要任何过滤参数）
data "aws_caller_identity" "current" {}

# 查询当前 Region 的 Default VPC
data "aws_vpc" "default" {
  default = true
}

# 查询最新的 Amazon Linux 2023 AMI
# 生产建议：name filter 不要拼入 x86_64，因为 AWS 未来可能调整 ARM AMI 命名规则
# 用独立的 architecture filter 明确指定架构，更稳健
data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# 查询当前 Region 可用的 AZ 列表
data "aws_availability_zones" "available" {
  state = "available"
}
```

### ③ 编写 `variables.tf`

```hcl
variable "aws_region" {
  type        = string
  description = "AWS 部署区域"
  default     = "us-east-1"
}

variable "environment" {
  type        = string
  description = "环境名称"
  default     = "dev"
}

variable "instance_type" {
  type        = string
  description = "EC2 实例类型"
  default     = "t2.micro"
}

# 复习实验三 Variables：把 SSH 来源 IP 参数化，而不是硬编码
# 生产环境：填写自己的出口 IP，格式 x.x.x.x/32
# 教学环境：可以暂时保留 0.0.0.0/0，但要意识到这是风险
variable "allowed_ssh_cidr" {
  type        = string
  description = "允许 SSH 的 CIDR，生产环境请填写自己的出口 IP（如 1.2.3.4/32）"
  default     = "0.0.0.0/0"  # 仅供教学，生产环境请收紧
}
```

### ④ 编写最基础的 `main.tf`（只有 provider，暂时没有 resource）

```hcl
terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}
```

### ⑤ 初始化并 Apply

```bash
terraform init
terraform validate
terraform apply
```

此时 apply 输出里显示 **0 to add, 0 to change, 0 to destroy**，因为我们还没有写任何 resource。但 Terraform 已经执行了 data source 的查询。

### ⑥ 用 console 查看 Data Source 的查询结果

```bash
terraform console
```

在 console 里逐行输入：

```hcl
> data.aws_caller_identity.current.account_id
"123456789012"

> data.aws_vpc.default.id
"vpc-0a1b2c3d..."

> data.aws_ami.amazon_linux.id
"ami-0abcdef1234567890"

> data.aws_ami.amazon_linux.name
"al2023-ami-2023.x.x.x-kernel-x.x-x86_64"

> data.aws_availability_zones.available.names
tolist(["us-east-1a", "us-east-1b", "us-east-1c"])

> exit
```

> 💡 **观察与思考：** 这里查询到的 AMI ID 和你在 AWS Console 里手动查到的是同一个。这意味着如果 Amazon 下个月发布新版 Amazon Linux 2023，`most_recent = true` 会让下次 plan 查到新 AMI——Terraform 会提示 EC2 需要重建。这就是"动态发现"的意义：代码永远不会因为 AMI 更新而失效，不需要有人手动去改硬编码的 AMI ID。

---

## 阶段二：Data Source 在 State 里的真实形态

### ① 查看 State 列表

```bash
terraform state list
```

你会看到：

```
data.aws_ami.amazon_linux
data.aws_availability_zones.available
data.aws_caller_identity.current
data.aws_vpc.default
```

注意：**全部都是 `data.` 开头，没有任何普通 resource**。

### ② 查看单个 Data Source 的完整 State 内容

```bash
terraform state show data.aws_ami.amazon_linux
```

你会看到 AMI 的完整属性——架构、描述、创建时间等。这些属性全部来自 AWS API 的查询结果，被 Terraform 缓存进 State。

### ③ 打开 State 文件，找到 "mode" 字段

```bash
cat terraform.tfstate | python3 -m json.tool | grep -A2 '"mode"'
```

在 JSON 里你能看到 `"mode": "data"` 这个字段。这是 Terraform 区分 data source 和 resource 的标志位。普通 resource 对应的是 `"mode": "managed"`。

> 💡 **观察与思考（本实验最重要的思考点）：**
>
> 现在执行 `terraform destroy`，再执行 `terraform state list`——State 是空的，所有 `data.` 条目都消失了。
>
> 但是你的 Default VPC 还在吗？**还在。** 你的 AMI 还在吗？**还在。**
>
> `terraform destroy` 销毁的是 Terraform 创建的 resource，data source 只是查询记录，销毁时只是清除 State 里的缓存，AWS 里对应的东西完全不受影响。这就是 data source "只读"的真实含义。在生产环境里，这个理解能避免你因为误判而恐慌。

🚀 **阶段二学习闭环：** 你已经用 `terraform state list` 亲眼看到了 data source 在 State 里的形态，并且理解了 `mode: "data"` 和 `mode: "managed"` 的区别。State 里有它，不等于 Terraform 管理它——这个细节在排查生产问题时会救你很多次。

---

## 阶段三：完整资源联动——Data Source → SG → EC2

这是本实验的核心阶段。把"查询"和"创建"连起来，完成真正的**自动发现 + 资源联动**。

### ① 在 `main.tf` 里追加 Security Group 和 EC2

```hcl
# Security Group：vpc_id 直接引用 data source，隐式依赖自动建立
resource "aws_security_group" "demo" {
  name        = "${var.environment}-demo5-sg"
  description = "Demo5 security group"
  vpc_id      = data.aws_vpc.default.id  # ← 引用 data source，隐式依赖

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.allowed_ssh_cidr]  # 引用变量，生产环境传入自己的出口 IP
    # 教学时 default = "0.0.0.0/0"，实际部署时在 dev.tfvars 里写 allowed_ssh_cidr = "你的IP/32"
    # 这里同时复习了实验三的 Variables——安全配置不应该硬编码，而是通过变量注入
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "${var.environment}-demo5-sg"
  }
}

# EC2：ami 引用 data source，security_groups 引用上面的 SG
# 两条隐式依赖链，Terraform 自动推导执行顺序
resource "aws_instance" "demo" {
  ami                    = data.aws_ami.amazon_linux.id  # ← data source
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.demo.id]       # ← resource 引用

  tags = {
    Name = "${var.environment}-demo5-server"
  }
}
```

### ② 执行 Plan，观察依赖顺序

```bash
terraform plan
```

仔细看 plan 输出，你会发现 Terraform 先规划 data source 的查询，再规划 SG 的创建，最后规划 EC2 的创建。这个顺序是 Terraform 通过分析引用关系自动推导出来的，没有人手动指定。

> 💡 **观察与思考：** 没有人告诉 Terraform"先查 VPC，再建 SG，再建 EC2"。每一条 `data.xxx.yyy` 或 `resource.xxx.yyy` 的引用，都等于在 Terraform 的依赖图里画了一条有向边。`terraform graph` 可以把这张图可视化出来。

### ③ Apply 并用 state list 验证联动结果

```bash
terraform apply
terraform state list
```

现在你会同时看到 `data.` 和 resource 两类条目：

```
data.aws_ami.amazon_linux
data.aws_availability_zones.available
data.aws_caller_identity.current
data.aws_vpc.default
aws_instance.demo
aws_security_group.demo
```

### ④ 用 terraform console 验证整条链路的数据是否一致

```bash
terraform console
```

```hcl
> data.aws_vpc.default.id
"vpc-0a1b2c3d..."

> aws_security_group.demo.vpc_id
"vpc-0a1b2c3d..."   # 和上面完全一致，SG 确实建在正确的 VPC 里

> aws_instance.demo.ami
"ami-0abcdef..."    # 和 data.aws_ami.amazon_linux.id 一致

> aws_instance.demo.private_ip
"172.31.x.x"

> exit
```

### ⑤ 可视化依赖图

**快速过滤 AWS 相关边：**

```bash
terraform graph | grep aws
```

你会在输出里直接看到三条关键依赖边：

```
"aws_instance.demo" -> "aws_security_group.demo"
"aws_instance.demo" -> "data.aws_ami.amazon_linux"
"aws_security_group.demo" -> "data.aws_vpc.default"
```

**进阶：生成可视化 PNG（需要安装 Graphviz）：**

```bash
# 安装 Graphviz（EC2 Amazon Linux 上）
sudo yum install -y graphviz

# 生成依赖图 PNG
terraform graph | dot -Tpng > dependency-graph.png
```

生成的 `dependency-graph.png` 可以放进项目的 GitHub README，清晰展示整个基础设施的依赖拓扑。这在团队协作和技术面试展示中效果非常好。

**联动链路总览：**

```
data.aws_vpc.default
        |
        ▼
aws_security_group.demo          data.aws_ami.amazon_linux
        |                                    |
        └──────────────┬────────────────────┘
                       ▼
               aws_instance.demo
```

🚀 **阶段三学习闭环：** 你已经完成了"自动发现 + 资源联动"的完整闭环。Data Source 查询出来的属性直接成为 Resource 的参数，这条引用链同时也是 Terraform 的执行顺序依据。实验标题"自动发现与资源联动"在这里得到了完整体现。

---

## 阶段四：显式依赖 depends_on——没有引用关系的依赖

### 背景

有时候两个资源之间没有直接的属性引用，但逻辑上必须有先后顺序。例如：EC2 启动时需要从 S3 Bucket 拉取配置文件——但 `aws_instance` 资源里没有任何字段引用 S3，Terraform 无法感知它们之间的关系。

这时候需要 `depends_on`。

> **企业真实场景参考：IAM Role → Instance Profile → EC2**
>
> 在实际 AWS 项目里，`depends_on` 最常出现在 IAM 相关的资源链上。例如：
>
> ```hcl
> resource "aws_instance" "app" {
>   iam_instance_profile = aws_iam_instance_profile.app.name  # 隐式依赖 profile
>
>   # 但 policy attachment 没有被任何属性引用，必须显式声明
>   depends_on = [aws_iam_role_policy_attachment.app_policy]
> }
> ```
>
> 这是因为 EC2 的 `iam_instance_profile` 字段只引用了 Profile 本身，但 Profile 背后的 IAM Policy Attachment 如果还没完成，EC2 启动时就没有对应权限。这个依赖关系 Terraform 的引用分析捕捉不到，必须用 `depends_on` 补充声明。
>
> 本实验用 S3 作为示范，目的是让代码简单易懂。实验八（IAM 权限体系）会完整演示上面这个真实场景。

### ① 在 `main.tf` 里追加 S3 Bucket，并更新 EC2

```hcl
# S3 Bucket：存放 EC2 启动时需要拉取的配置文件
# 用 account_id 保证 bucket 名全局唯一
resource "aws_s3_bucket" "config" {
  bucket = "${var.environment}-demo5-config-${data.aws_caller_identity.current.account_id}"

  tags = {
    Name = "${var.environment}-config-bucket"
  }
}

# 更新 EC2，加上显式依赖
resource "aws_instance" "demo" {
  ami                    = data.aws_ami.amazon_linux.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [aws_security_group.demo.id]

  # EC2 不引用 S3 的任何属性，但逻辑上必须等 S3 建好才能启动
  # 如果不加这行，Terraform 可能并发创建 EC2 和 S3，EC2 启动时 Bucket 还不存在
  depends_on = [aws_s3_bucket.config]

  tags = {
    Name = "${var.environment}-demo5-server"
  }
}
```

### ② Plan，观察 depends_on 的效果

```bash
terraform plan
```

Terraform 现在知道必须在 `aws_s3_bucket.config` 建好之后才能创建 `aws_instance.demo`，即使后者没有引用前者的任何属性。

> 💡 **观察与思考：** `depends_on` 的代价是什么？它是一个"大锤"——一旦加上，只要 `aws_s3_bucket.config` 的任何属性发生变化，`aws_instance.demo` 都会被标记为需要重新评估，即使 EC2 本身什么都没变。所以**能用隐式依赖就用隐式依赖，`depends_on` 只在真的没有引用关系时才用**。在实际项目里，`depends_on` 出现得越多，说明架构耦合越重，值得留意。

### ③ Apply

```bash
terraform apply
```

Apply 完成后，`terraform state list` 输出：

```
data.aws_ami.amazon_linux
data.aws_availability_zones.available
data.aws_caller_identity.current
data.aws_vpc.default
aws_instance.demo
aws_s3_bucket.config
aws_security_group.demo
```

🚀 **阶段四学习闭环：** 你现在掌握了依赖声明的两种手段：隐式（引用即依赖）和显式（`depends_on`）。隐式是 Terraform 推荐的方式，显式是兜底手段。知道什么时候用哪个，是 Terraform 进阶的重要判断力。

---

## 阶段五：编写 `outputs.tf`，汇总关键信息

```hcl
output "account_id" {
  description = "当前 AWS 账号 ID（来自 data source）"
  value       = data.aws_caller_identity.current.account_id
}

output "default_vpc_id" {
  description = "Default VPC ID（来自 data source）"
  value       = data.aws_vpc.default.id
}

output "ami_id_used" {
  description = "实际使用的 AMI ID（来自 data source，每次查询可能不同）"
  value       = data.aws_ami.amazon_linux.id
}

output "instance_id" {
  description = "EC2 实例 ID"
  value       = aws_instance.demo.id
}

output "instance_private_ip" {
  description = "EC2 私有 IP"
  value       = aws_instance.demo.private_ip
}

output "config_bucket_name" {
  description = "配置 S3 Bucket 名称"
  value       = aws_s3_bucket.config.bucket
}
```

执行 `terraform output` 可以看到所有输出值。这正是下一步实验六（Remote State）的基础——其他工作区可以通过 `terraform_remote_state` 读取这些 output 值，实现跨工作区的数据共享。

---

## 📸 GitHub 截图指引

做完实验、执行清理之前，先把关键输出截图保存。这些截图是你学习成果的可视化证明，放进 GitHub 后能让任何人（包括面试官）在5秒内理解你做了什么。

### 推荐截图清单

**截图 1 — `terraform state list` 混合输出**

```bash
terraform state list
```

截取显示 `data.` 和普通 resource 同时出现的那一屏。这是本实验最直观的成果，一行 `data.xxx`、一行 `aws_xxx`，对比鲜明。

**截图 2 — 依赖边（graph 过滤输出）**

```bash
terraform graph | grep aws
```

截取包含三条箭头的输出（SG→VPC、EC2→SG、EC2→AMI），对应本实验的完整联动链路。

**截图 3 — 依赖图 PNG（Graphviz 可视化）**

```bash
# EC2 上安装 Graphviz
sudo yum install -y graphviz

# 生成并保存到 screenshots 目录
mkdir -p screenshots
terraform graph | dot -Tpng > screenshots/dependency-graph.png
```

如果 EC2 上安装 Graphviz 不方便，把 `terraform graph` 的 DOT 输出复制到 [https://dreampuf.github.io/GraphvizOnline/](https://dreampuf.github.io/GraphvizOnline/) 在线渲染后截图。这张图是 README 的主图，放在最显眼的位置。

**截图 4 — terraform console 查询**

```bash
terraform console
```

截取查询 `data.aws_ami.amazon_linux.id` 和 `aws_security_group.demo.vpc_id` 两行输出，清晰展示 data source 的值已经流入了 resource。

**截图 5 — State 文件 mode 字段**

```bash
cat terraform.tfstate | python3 -m json.tool | grep -A2 '"mode"'
```

截取同时出现 `"mode": "data"` 和 `"mode": "managed"` 的那一段。这是 State 区分两类资源的直接证据。日本面试里能用这张截图撑起一段关于 Terraform State 内部结构的对话，远超大多数初级候选人的表达深度。

**截图 6 — AWS Console 验证**

登录 AWS Console，截取 EC2 实例详情页（AMI ID + 安全组），验证 Terraform 创建的资源与 data source 查到的值一致。

---

### 推荐 GitHub 目录结构

```
terraform-learning-lab/
└── lab05-data-sources/
    ├── main.tf
    ├── data.tf
    ├── variables.tf
    ├── outputs.tf
    ├── environments/
    │   └── dev.tfvars
    ├── screenshots/
    │   ├── 01-state-list.png          # data. 和 resource 混合
    │   ├── 02-graph-edges.png         # grep aws 过滤输出
    │   ├── 03-dependency-graph.png    # Graphviz 可视化（README 主图）
    │   ├── 04-console-queries.png     # data source 值流入 resource
    │   ├── 05-state-mode-field.png    # mode:data vs mode:managed
    │   └── 06-aws-console-ec2.png     # AWS Console 验证
    └── README.md
```

### README.md 建议结构

```markdown
## Lab 5 — Data Sources & Resource Dependencies

**核心知识点：**
- Data Source 查询已有资源，零副作用，不被 `terraform destroy` 删除
- 隐式依赖：引用即依赖，Terraform 自动推导执行顺序
- State 中 `mode: data` vs `mode: managed` 的本质区别

**基础设施依赖图：**

![Dependency Graph](screenshots/03-dependency-graph.png)

**关键输出对照：**

| 截图 | 说明 |
|------|------|
| ![](screenshots/01-state-list.png) | data. 和 resource 同时出现在 State |
| ![](screenshots/02-graph-edges.png) | 三条隐式依赖边 |
| ![](screenshots/04-console-queries.png) | data source 的值流入 resource |
| ![](screenshots/05-state-mode-field.png) | mode:data vs mode:managed |
```

> 💡 **面试加分：** `dependency-graph.png` 放在 README 最显眼的位置。面试官翻到这张图，能立刻看出你理解 Terraform 的依赖分析机制，而不只是会执行 `terraform apply`。这张图说明的东西，比任何文字描述都更直观。

---

## 🧹 实验清理

```bash
cd /home/ec2-user/tf-pro/demo5
terraform destroy
```

销毁后验证：

```bash
terraform state list
# 应该输出空，或者只剩空行
```

然后登录 AWS Console，确认 Default VPC 还在——验证 `terraform destroy` 没有影响任何 data source 对应的 AWS 资源。

---

## 📊 实验终极总结

| Terraform 元素 | 在本实验中的作用 | 编程语言类比 |
|----------------|-----------------|-------------|
| `data "xxx" "y" {}` | 查询 AWS 已有资源的属性，零副作用 | 读取环境变量 / 调用只读 API |
| `resource "xxx" "y" {}` | 创建并管理 AWS 资源 | `new` / 实例化对象 |
| 隐式依赖（属性引用） | 通过引用关系自动建立执行顺序 | 函数的返回值作为另一个函数的入参 |
| `depends_on` | 显式声明无引用关系的顺序依赖 | `await` 一个没有返回值的异步操作 |
| `data.` in State | data source 的查询缓存，非 managed resource | 内存缓存，不是数据库记录 |
| `terraform state list` | 查看当前 State 里所有条目（含 data 和 resource） | 查看进程列表 / 内存快照 |

---

## 📌 核心结论

Data Source 和 Resource 是 Terraform 里两种完全不同的声明——Resource 说"帮我造这个"，Data Source 说"帮我找到这个"。两者之间通过属性引用建立联动，Terraform 自动分析引用图决定执行顺序，这就是"自动发现与资源联动"的完整含义。

**进入 State 不等于被管理**：`terraform state list` 里看到 `data.xxx` 不代表 Terraform 拥有它，`terraform destroy` 也不会碰它。区分这一点，能避免很多在生产环境里误判资源归属的问题。

**依赖声明的选择原则**：能用隐式依赖就用隐式依赖，它让代码意图更清晰、依赖关系更精确；`depends_on` 是工具箱里的大锤，只在真正没有引用关系时才动用。

# ALB + Auto Scaling Group + EC2 高可用弹性 Web 架构实验

> 使用 Terraform 在 AWS 上从零部署一套高可用、可弹性伸缩的 Web 服务：Application Load Balancer（ALB）+ Auto Scaling Group（ASG）+ 跨可用区 EC2 实例。本文档既是实验步骤说明，也可作为 GitHub 项目说明与面试展示材料。

> **实验执行环境**：本实验在 AWS 东京区域（`ap-northeast-1`）的一台 EC2 实例上操作，Terraform 工作目录为 `/home/ec2-user/tf-pro/demo7`。下文所有 `terraform` 命令均在该实例的终端中执行，部署的目标区域同为 `ap-northeast-1`（即“在东京的 EC2 上，用 Terraform 在东京区部署这套架构”）。

## 目录

- [一、架构概览与架构对比](#一架构概览与架构对比)
- [二、技术栈与资源清单](#二技术栈与资源清单)
- [三、详细实验步骤](#三详细实验步骤)
- [四、截图指南（面试展示用）](#四截图指南面试展示用)
- [五、部署与验证](#五部署与验证)
- [六、避坑指南](#六避坑指南)
- [七、进阶配置](#七进阶配置)
- [八、成本与资源清理](#八成本与资源清理)
- [九、故障排查](#九故障排查)
- [十、参考资料](#十参考资料)

## 一、架构概览与架构对比

```
Internet
    │
    ▼
┌─────────────────────────────────────┐
│   Application Load Balancer (ALB)  │
│        (internet-facing)            │
└─────────────────────────────────────┘
    │                       │
    ▼                       ▼
┌──────────┐           ┌──────────┐
│ Subnet A │           │ Subnet C │
│ (AZ-1a)  │           │ (AZ-1c)  │
└──────────┘           └──────────┘
    │                       │
    ▼                       ▼
┌──────────┐           ┌──────────┐
│ EC2 实例 │           │ EC2 实例 │
│ (httpd)  │           │ (httpd)  │
└──────────┘           └──────────┘
         Auto Scaling Group
```### 资源依赖关系

```mermaid
flowchart TB
    subgraph Network["🌐 网络层"]
        VPC[VPC]
        IGW[Internet Gateway]
        Subnets[两个公有子网]
        RouteTables[路由表（含关联）]
    end

    subgraph Security["🔒 安全组层"]
        ALB_SG[ALB 安全组]
        EC2_SG[EC2 安全组]
    end

    subgraph LB["⚖️ 负载均衡层"]
        TG[目标组]
        ALB[应用负载均衡器]
        Listener[监听器]
    end

    subgraph ASG["📈 自动伸缩层"]
        LT[启动模板]
        ASG_Group[Auto Scaling Group]
    end

    VPC --> IGW
    VPC --> Subnets
    Subnets --> RouteTables
    IGW --> RouteTables

    VPC --> ALB_SG
    VPC --> EC2_SG
    ALB_SG --> EC2_SG

    VPC --> TG
    Subnets --> ALB
    ALB_SG --> ALB
    RouteTables --> ALB
    IGW --> ALB

    TG --> Listener
    ALB --> Listener

    AMI[AMI 数据源] --> LT
    EC2_SG --> LT
    LT --> ASG_Group
    TG --> ASG_Group
    Subnets --> ASG_Group
    Listener --> ASG_Group
```

![架构依赖关系图（渲染版）](screenshots/00-dependence-photos.png)

> 资源依赖：网络层 → 安全组层 → 负载均衡层 → 自动伸缩层；启动模板依赖 AMI 与安全组，ASG 同时关联启动模板、目标组、子网与监听器。


### 架构对比：静态双机 vs ALB + ASG

| 特性 | 静态双机架构 | ALB + Auto Scaling 架构 |
| --- | --- | --- |
| 实例管理 | 手动创建 2 个固定的 `aws_instance` 资源 | 通过 `aws_autoscaling_group` 动态管理 |
| 高可用策略 | 手动分布在 2 个 AZ，一台宕机则服务能力减半 | 自愈：ASG 自动检测并替换不健康实例 |
| 弹性伸缩 | 固定 2 台，无法应对流量变化 | 动态：可基于 CPU 等指标自动增减实例数 |
| 配置载体 | 直接在 `aws_instance` 中定义 | 使用 `aws_launch_template` 作为实例配置模板 |
| 与 ALB 集成 | 手动使用 `aws_lb_target_group_attachment` 挂载 | ASG 通过 `target_group_arns` 自动注册/注销实例 |

## 二、技术栈与资源清单

- **核心服务**：VPC、EC2、Auto Scaling Group（ASG）、Application Load Balancer（ALB）、Launch Template
- **Terraform 核心资源**：
  - `aws_launch_template`：定义 EC2 的配置模板（AMI、机型、User Data、安全组等）
  - `aws_autoscaling_group`：声明 ASG，关联启动模板、VPC 子网与目标组，并设定 `min_size` / `max_size` / `desired_capacity`
  - `aws_autoscaling_policy`（可选）：定义动态伸缩策略（如 CPU 利用率超过 70% 时自动扩容）
  - `aws_lb` / `aws_lb_target_group` / `aws_lb_listener`：创建 ALB、目标组及监听器
- **User Data 脚本**：在 `aws_launch_template` 中通过 `user_data` 传递，用于安装 Apache (`httpd`) 并写入测试页面

### 目录结构

```
alb-asg-cluster/
├── modules/                 # 可复用 Terraform 模块
│   ├── networking/          # VPC、子网、IGW、路由表
│   ├── security/            # ALB 安全组 + EC2 安全组
│   ├── loadbalancing/       # ALB、目标组、监听器
│   └── autoscaling/         # 启动模板、ASG
├── environments/
│   └── dev/                 # 开发环境：组合各模块
│       ├── main.tf
│       ├── variables.tf
│       ├── outputs.tf
│       ├── terraform.tfvars
│       └── provider.tf
└── screenshots/             # 实验过程截图（面试展示用）
```

> 说明：本仓库将上述资源封装为 4 个可复用模块，下面步骤中的资源定义对应到对应模块文件中。

## 三、详细实验步骤

### 第一部分：网络环境（复用或新建）

1. 创建 VPC：CIDR 网段 `10.0.0.0/16`（见 `modules/networking/main.tf`）
2. 创建子网：
   - `ap-northeast-1a`：`10.0.1.0/24`
   - `ap-northeast-1c`：`10.0.2.0/24`
3. 创建 Internet 网关（IGW）并挂载到 VPC
4. 配置路由表：添加 `0.0.0.0/0` 指向 IGW 的路由，并关联到两个子网

### 第二部分：安全组（Security Groups，链式防护）

利用“安全组引用”实现层层防护：

1. **ALB 安全组**（`alb_sg`）：
   - 入站规则：允许来自 `0.0.0.0/0` 的 HTTP（80）流量
2. **EC2 安全组**（`ec2_sg`）：
   - 入站规则：仅允许来自 `alb_sg` 安全组的 HTTP（80）流量
   - 出站规则：默认允许所有流量

### 第三部分：启动模板（Launch Template）

配置 ASG 用于启动 EC2 的标准模板：

```hcl
resource "aws_launch_template" "web" {
  name_prefix            = "web-template-"
  image_id               = data.aws_ami.amazon_linux_2.id
  instance_type          = "t3.micro"
  vpc_security_group_ids = [aws_security_group.ec2_sg.id]

  user_data = base64encode(<<-EOF
    #!/bin/bash
    # 等待网络就绪
    for i in {1..12}; do
      if curl -s --max-time 5 http://169.254.169.254/latest/meta-data/ > /dev/null 2>&1; then
        echo "Network is ready"
        break
      fi
      echo "Waiting for network... attempt $i"
      sleep 5
    done

    # Amazon Linux 2 用 yum！
    yum install -y httpd

    mkdir -p /var/www/html
    echo "<h1>Hello from $(hostname -f)</h1>" > /var/www/html/index.html

    systemctl enable httpd
    systemctl start httpd
  EOF
  )
}
```

> 注意：`user_data` 必须使用 `base64encode()` 函数处理。`$(hostname -f)` 会使各实例打印自身主机名，便于验证负载均衡效果。

### 第四部分：Auto Scaling Group（ASG）

实现高可用与弹性的核心组件：

```hcl
resource "aws_autoscaling_group" "web" {
  name                = "web-asg"
  vpc_zone_identifier = [aws_subnet.subnet_a.id, aws_subnet.subnet_c.id]
  target_group_arns   = [aws_lb_target_group.web.arn] # 关联到 ALB 目标组

  min_size         = 2
  max_size         = 4
  desired_capacity = 2

  launch_template {
    id      = aws_launch_template.web.id
    version = "$Latest" # 使用最新版本的启动模板
  }

  health_check_type         = "ELB" # 启用 ELB 健康检查
  health_check_grace_period = 300

  tag {
    key                 = "Name"
    value               = "web-asg-instance"
    propagate_at_launch = true
  }
}
```

> 机制解析：当 `min_size = 2`、`desired_capacity = 2` 时，ASG 会确保至少保持 2 台运行状态的实例。若某台实例宕机，ASG 会自动补建新实例。

### 第五部分：Application Load Balancer（ALB）

1. 创建目标组（`aws_lb_target_group`）：协议 HTTP，端口 80，健康检查路径为 `/`
2. 创建 ALB（`aws_lb`）：类型为 `application`，设置为 `internet-facing`，并指定两个子网
3. 创建监听器（`aws_lb_listener`）：监听 80 端口，将流量转发至目标组

### 第六部分：输出与验证

1. 在 `outputs.tf` 中输出 ALB 的 DNS 域名
2. 部署完成后访问该 DNS 域名，多次刷新页面可观察到不同的主机名响应，验证负载均衡转发机制
3. 可手动终止一台 EC2 实例，观察 ASG 的自愈机制（自动拉起新实例以维持 `desired_capacity`）

## 四、截图指南（面试展示用）

为方便在 GitHub 上向面试官展示，建议按以下清单在每个阶段截图，并统一放入 `screenshots/` 目录，文件名按序号命名（仓库已包含 `screenshots/01-dependence-photos.png` 作为示例）：

| 序号 | 截图内容 | AWS 控制台位置 | 建议文件名 |
| --- | --- | --- | --- |
| 01 | `terraform apply` 执行过程与资源创建结果（终端） | Tokyo EC2 终端（SSH 登录） | `01-terraform-apply.png` |
| 02 | VPC 与两个跨 AZ 子网概览 | VPC → Your VPCs / Subnets | `02-vpc-subnets.png` |
| 03 | 两个安全组及其入站规则（ALB SG 允许 0.0.0.0/0:80，EC2 SG 引用 ALB SG） | EC2 → Security Groups | `03-security-groups.png` |
| 04 | 启动模板配置（机型、User Data） | EC2 → Launch Templates | `04-launch-template.png` |
| 05 | ASG 概览（min/max/desired=2、Health check type=ELB、Target group 已关联） | EC2 → Auto Scaling Groups | `05-asg-overview.png` |
| 06 | ASG 实例标签页：2 台实例均为 `Healthy` / `InService` | EC2 → ASG → Instances | `06-asg-instances.png` |
| 07 | ALB 概览（DNS 名称、Scheme=internet-facing、跨 2 个 AZ） | EC2 → Load Balancers | `07-alb-overview.png` |
| 08 | 目标组 Targets 标签页：2 个 `healthy` 目标 | EC2 → Target Groups → Targets | `08-target-group.png` |
| 09 | 浏览器访问 ALB DNS，页面显示主机名 A | 浏览器 | `09-browser-host-a.png` |
| 10 | 刷新浏览器，页面显示主机名 B（证明负载均衡） | 浏览器 | `10-browser-host-b.png` |
| 11 | 手动终止一台实例前的实例列表 | EC2 → Instances | `11-before-terminate.png` |
| 12 | ASG Activity 历史：Terminate + Launch 记录（自愈证据） | EC2 → ASG → Activity | `12-asg-activity.png` |
| 13 | 自愈后实例列表恢复 2 台 `Running` / `Healthy` | EC2 → Instances / ASG | `13-after-heal.png` |
| 14 | `terraform destroy` 清理结果（终端） | Tokyo EC2 终端（SSH 登录） | `14-terraform-destroy.png` |

> 提示：截图时请在浏览器地址栏完整显示 ALB DNS，并在 ALB / 目标组页面确认实例状态为 `healthy`——这是面试中最有说服力的证据。截图 09 + 10（不同主机名）与 11 + 12 + 13（自愈）是整套实验的亮点，务必保留。

## 五、部署与验证

### 前置要求

- 一台位于 AWS 东京区域（`ap-northeast-1`）的 EC2 实例（实验操作机），通过 SSH 登录：`ssh ec2-user@<该EC2的公网IP>`
- 该 EC2 上已安装 [Terraform](https://www.terraform.io/downloads)（>= 1.0）；项目代码位于 `/home/ec2-user/tf-pro/demo7`
- AWS 凭证：推荐为这台 EC2 绑定具有相应权限的 IAM 角色（Instance Profile），免去在实例内配置密钥；也可执行 `aws configure`，或设置 `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` / `AWS_DEFAULT_REGION=ap-northeast-1`

### 部署命令

```bash
# 1. 登录东京区 EC2 并进入开发环境目录
ssh ec2-user@<EC2公网IP>
cd /home/ec2-user/tf-pro/demo7/environments/dev

# 2. 初始化（下载 AWS Provider）
terraform init

# 3. 验证配置语法
terraform validate

# 4. 查看执行计划
terraform plan

# 5. 应用配置（约 5–10 分钟，完成后输出 ALB DNS）
terraform apply
```

### 输出示例

```
Outputs:

alb_dns_name = "alb-asg-demo-alb-1234567890.ap-northeast-1.elb.amazonaws.com"
asg_name     = "alb-asg-demo-asg"
vpc_id       = "vpc-0123456789abcdef0"
```

### 验证负载均衡

在浏览器访问输出的 ALB DNS，多次刷新可见不同主机名：

```
Hello from ip-10-0-1-123.ap-northeast-1.compute.internal
Hello from ip-10-0-2-234.ap-northeast-1.compute.internal
```

### 验证自愈机制

```bash
# 1. 查看当前运行的实例
aws ec2 describe-instances \
  --filters "Name=tag:Name,Values=alb-asg-demo-asg-instance" \
  --query 'Reservations[*].Instances[*].[InstanceId,State.Name]' \
  --output table

# 2. 手动终止一台实例
aws ec2 terminate-instances --instance-ids <instance-id>

# 3. 等待 2–3 分钟，观察 ASG 自动启动新实例
aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names alb-asg-demo-asg
```

## 实验结果截图（实际运行记录）

> 以下为本次在 AWS 东京区域 EC2（`/home/ec2-user/tf-pro/demo7`）上实际运行的截图，按实验阶段排列，作为架构正确性与自愈能力的证据。

### 1. 部署：Terraform Apply

![terraform apply 执行结果](screenshots/01-terraform-apply.png)

### 2. 网络层：VPC 与跨 AZ 子网

![VPC 与两个子网](screenshots/02-vpc-subnets.png)

### 3. 安全组：链式防护

![ALB 安全组与 EC2 安全组](screenshots/03-security-groups.png)

### 4. 启动模板

![启动模板配置](screenshots/04-launch-template.png)

### 5. Auto Scaling Group

![ASG 概览（min/max/desired=2，ELB 健康检查）](screenshots/05-asg-overview.png)

![ASG 实例：2 台 InService/Healthy](screenshots/06-asg-instances.png)

### 6. Application Load Balancer 与目标组

![ALB 概览（internet-facing，跨 2 AZ）](screenshots/07-alb-overview.png)

![目标组 Targets：2 个 healthy](screenshots/08-target-group.png)

### 7. 负载均衡验证（核心亮点）

访问 ALB DNS 多次刷新，返回不同主机名，证明流量被分发到不同实例：

![浏览器返回主机名 A](screenshots/09-browser-host-a.png)

![刷新后返回主机名 B](screenshots/10-browser-b.png)

### 8. 自愈机制验证（核心亮点）

手动终止一台实例后，ASG 自动拉起新实例以维持 `desired_capacity`：

![终止前实例列表](screenshots/11-before-terminate.png)

![ASG Activity：Terminate + Launch 记录](screenshots/12-asg-activity.png)

![自愈后实例恢复 2 台 Running/Healthy](screenshots/13-after-heal.png)

### 9. 资源清理

![terraform destroy 清理结果](screenshots/14-terraform-destroy.png)
## 六、避坑指南

1. **ASG 与目标组关联**：无需使用 `aws_lb_target_group_attachment`，直接在 ASG 中配置 `target_group_arns` 参数即可自动完成实例注册与注销。
2. **健康检查类型**：务必将 ASG 的 `health_check_type` 设置为 `"ELB"`，否则 ASG 将不会依据负载均衡器上报的不健康状态替换实例。
3. **显式依赖管理（`depends_on`）**：建议在 ASG 资源中增加 `depends_on = [aws_lb_listener.web]`，保证 ALB 监听器就绪后再建组。
4. **User Data 编码**：在 `aws_launch_template` 中传递脚本时必须经过 `base64encode()` 处理。
5. **资源清理**：实验结束后执行 `terraform destroy` 清理所有基础设施，重点检查 ALB 和 ASG，避免产生额外费用。

6. **AMI 系统与包管理器必须匹配**：先确认 AMI 系统版本——Amazon Linux 2 用 `yum`，Amazon Linux 2023 用 `dnf`。本实验的数据源 `data.aws_ami.amazon_linux_2` 已锁定 AL2，故 User Data 用 `yum install -y httpd`；若误用 `dnf`，AL2 上命令不存在会直接报错、httpd 装不上、端口 80 无监听、ALB 健康检查一直失败。修改启动模板时务必选对 Source version，避免配置被旧版本覆盖。

## 七、进阶配置

### 添加动态伸缩策略

```hcl
resource "aws_autoscaling_policy" "scale_up" {
  name                   = "${var.project_name}-scale-up"
  scaling_adjustment     = 1
  adjustment_type        = "ChangeInCapacity"
  cooldown               = 300
  autoscaling_group_name = aws_autoscaling_group.web.name
}

resource "aws_cloudwatch_metric_alarm" "high_cpu" {
  alarm_name          = "${var.project_name}-high-cpu"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 2
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 120
  statistic           = "Average"
  threshold           = 70
  alarm_actions       = [aws_autoscaling_policy.scale_up.arn]

  dimensions = {
    AutoScalingGroupName = aws_autoscaling_group.web.name
  }
}
```

### 添加 HTTPS 支持

1. 在 AWS Certificate Manager（ACM）中申请证书
2. 修改 ALB 监听器，新增 443 端口并配置 `certificate_arn`

## 八、成本与资源清理

- 约 **$0.05/小时**（2× t3.micro + ALB + 数据传输），实验后务必执行 `terraform destroy`
- 删除顺序由 Terraform 自动处理：ASG → Launch Template → ALB Listener → 目标组 → ALB → 安全组 → IGW → 子网 → VPC

```bash
cd environments/dev
terraform destroy   # 输入 yes 确认
```

## 九、故障排查

1. **实例无法注册到目标组**：检查 EC2 安全组是否允许来自 ALB 的流量；`systemctl status httpd` 确认 httpd 已启动；检查目标组健康检查路径与端口
2. **无法访问 ALB DNS**：等待 2–3 分钟让实例完全启动；确认 ALB 安全组允许公网 80 入站；确认目标组有 `healthy` 实例
3. **User Data 脚本未执行 / 装包失败**：SSH 登录实例查看 `/var/log/cloud-init-output.log`；或在 EC2 控制台 `Actions → Monitor and troubleshoot → Get system log` 直接看 User Data 报错。确认 AL2 用 `yum`、AL2023 用 `dnf`，且启动模板使用了 `base64encode()`
4. **Terraform apply 失败**：检查 AWS 凭证与 IAM 权限；可能是配额限制（如 VPC 数量上限）

## 十、参考资料

- [Terraform AWS Provider 文档](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [AWS Auto Scaling 用户指南](https://docs.aws.amazon.com/autoscaling/)
- [AWS Application Load Balancer 用户指南](https://docs.aws.amazon.com/elasticloadbalancing/latest/application/)

## 许可证

MIT License
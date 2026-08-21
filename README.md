# terraform-learning-lab

本仓库包含一系列 Terraform 实践实验，涵盖从基础到进阶的 AWS 基础设施管理技能，所有实验均在 AWS 环境中实际运行验证。

> 日本語版は [README.ja.md](./README.ja.md) を参照してください。

---

## 实验目录

### [alb-asg-cluster/](./alb-asg-cluster/)

使用 Terraform 在 AWS 上部署高可用、弹性伸缩的 Web 架构：**Application Load Balancer（ALB）+ Auto Scaling Group（ASG）+ 跨可用区 EC2 实例**。通过 4 个可复用模块（网络层、安全组层、负载均衡层、自动伸缩层）演示生产级架构的完整实现，并验证 ASG 自愈机制。

### [data-sources/](./data-sources/)

深入理解 Terraform **Data Sources 与资源依赖机制**。涵盖 `aws_ami`、`aws_vpc`、`aws_caller_identity`、`aws_availability_zones` 等常用数据源的使用，以及隐式依赖与显式依赖（`depends_on`）的实际应用，构建从"自动发现"到"资源联动"的完整链路，并使用 Graphviz 可视化依赖图。

### [remote-state/](./remote-state/)

掌握 Terraform **Backend 与 Remote State** 的团队协作模式。实验模拟基础设施团队与应用团队各自独立管理 State 文件、通过 `terraform_remote_state` 跨配置共享输出值，并提供 AWS S3 + DynamoDB、Azure Blob Storage、Google Cloud Storage 等真实云端 Backend 的配置参考。

---

## 技术栈

- **IaC 工具**：Terraform >= 1.5
- **云平台**：AWS（东京区域 `ap-northeast-1` / 美东 `us-east-1`）
- **核心服务**：VPC、EC2、ALB、ASG、S3、IAM

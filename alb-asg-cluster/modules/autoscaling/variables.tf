variable "project_name" {
  description = "项目名称，用于资源命名前缀"
  type        = string
}

variable "ami_id" {
  description = "EC2 实例使用的 AMI ID（Amazon Linux 2）"
  type        = string
}

variable "instance_type" {
  description = "EC2 实例类型"
  type        = string
  default     = "t3.micro"
}

variable "ec2_sg_id" {
  description = "EC2 安全组 ID"
  type        = string
}

variable "subnet_ids" {
  description = "ASG 跨可用区部署的子网 ID 列表"
  type        = list(string)
}

variable "target_group_arn" {
  description = "ALB 目标组 ARN，供 ASG 自动注册实例"
  type        = string
}

variable "listener_arn" {
  description = "ALB 监听器 ARN，用于 depends_on 保证顺序"
  type        = string
}

variable "min_size" {
  description = "ASG 最小实例数"
  type        = number
  default     = 2
}

variable "max_size" {
  description = "ASG 最大实例数"
  type        = number
  default     = 4
}

variable "desired_capacity" {
  description = "ASG 期望实例数"
  type        = number
  default     = 2
}

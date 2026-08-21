variable "project_name" {
  description = "项目名称，用于资源命名前缀"
  type        = string
}

variable "vpc_id" {
  description = "ALB 所在的 VPC ID"
  type        = string
}

variable "subnet_ids" {
  description = "ALB 部署的子网 ID 列表（至少两个可用区）"
  type        = list(string)
}

variable "alb_sg_id" {
  description = "ALB 安全组 ID"
  type        = string
}

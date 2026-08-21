variable "project_name" {
  description = "项目名称，用于资源命名前缀"
  type        = string
}

variable "vpc_id" {
  description = "安全组所在的 VPC ID"
  type        = string
}

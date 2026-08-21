variable "project_name" {
  type        = string
  description = "项目名称"
}
variable "environment" {
  type        = string
  description = "环境标识 (dev/prod)"
}
variable "db_password" {
  type        = string
  description = "数据库密码"
  sensitive   = true
}
variable "server_ports" {
  type        = list(number)
  description = "开放端口列表"
  default     = [80, 443]
}

variable "project_name" {
  type        = string
  description = "项目名称"
  default     = "acme-platform"
}

variable "environment" {
  type        = string
  description = "环境标识 (dev / staging / prod)"
  default     = "dev"
}

variable "availability_zones" {
  type        = list(string)
  description = "可用区列表 — 每个 AZ 对应一个子网"
  default     = ["az-1", "az-2", "az-3"]
}

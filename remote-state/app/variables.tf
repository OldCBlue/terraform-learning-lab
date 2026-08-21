variable "app_name" {
  type        = string
  description = "应用名称"
  default     = "payment-service"
}

variable "app_version" {
  type        = string
  description = "应用版本号"
  default     = "1.0.0"
}

variable "replicas" {
  type        = number
  description = "应用副本数量"
  default     = 2

  validation {
    condition     = var.replicas >= 1 && var.replicas <= 6
    error_message = "副本数量必须在 1 到 6 之间。"
  }
}

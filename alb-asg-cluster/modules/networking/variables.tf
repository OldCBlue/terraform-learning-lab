variable "project_name" {
  description = "项目名称，用于资源命名前缀"
  type        = string
}

variable "vpc_cidr" {
  description = "VPC 的 CIDR 网段"
  type        = string
  default     = "10.0.0.0/16"
}

variable "subnet_a_cidr" {
  description = "可用区 a 的子网 CIDR"
  type        = string
  default     = "10.0.1.0/24"
}

variable "subnet_c_cidr" {
  description = "可用区 c 的子网 CIDR"
  type        = string
  default     = "10.0.2.0/24"
}

variable "az_a" {
  description = "第一个可用区（如 ap-northeast-1a）"
  type        = string
}

variable "az_c" {
  description = "第二个可用区（如 ap-northeast-1c）"
  type        = string
}

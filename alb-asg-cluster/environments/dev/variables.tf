variable "aws_region" {
  description = "AWS 区域"
  type        = string
  default     = "ap-northeast-1"
}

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

variable "instance_type" {
  description = "EC2 实例类型"
  type        = string
  default     = "t3.micro"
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

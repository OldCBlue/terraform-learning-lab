variable "aws_region" {
  type        = string
  description = "AWS 区域"
  default     = "ap-northeast-1"   # 东京 Region — 与简历目标市场保持一致
}

variable "project_name" {
  type        = string
  description = "项目名称，用于资源命名和标签"
  default     = "acme-platform"
}

variable "state_bucket_suffix" {
  type        = string
  description = "S3 桶名后缀（需全球唯一，建议填入 AWS Account ID）"
  # 故意不设 default，强制学习者显式填写，避免桶名冲突
}

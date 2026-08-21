terraform {
  required_version = ">= 1.5.0"

  # Bootstrap 本身使用 local backend
  # 原因：创建 S3 桶的配置不能把自己的 state 存在还不存在的桶里
  # 创建完成后，其他所有配置才切换到 s3 backend
  backend "local" {
    path = "../../shared-state/bootstrap.tfstate"
  }

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      ManagedBy   = "Terraform"
      Lab         = "lab06-bonus-s3"
    }
  }
}

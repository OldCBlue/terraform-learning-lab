terraform {
  required_version = ">= 1.5.0"

  # -------------------------------------------------------------------
  # Backend 配置：将 State 存储到「共享目录」
  # 🔑 这里用 local backend 模拟真实团队使用的 S3 / Azure Blob / GCS
  #    真实环境只需把 "local" 换成 "s3"/"azurerm"/"gcs" 并填入桶信息
  # -------------------------------------------------------------------
  backend "local" {
    path = "../shared-state/network.tfstate"
  }

  required_providers {
    local = {
      source  = "hashicorp/local"
      version = "~> 2.4"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.5"
    }
  }
}

terraform {
  required_version = ">= 1.5.0"

  # -------------------------------------------------------------------
  # Backend 配置：应用层有自己独立的 State 文件
  # 🔑 网络层 (network.tfstate) 与应用层 (app.tfstate) 完全独立
  #    两个团队可以独立 plan / apply，互不阻塞
  # -------------------------------------------------------------------
  backend "local" {
    path = "../shared-state/app.tfstate"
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

terraform {
  required_version = ">= 1.5.0"

  # -------------------------------------------------------------------
  # 🔑 Partial Configuration — backend 参数通过 -backend-config 注入
  #    原因：bucket 名含 Account ID，不应硬编码在代码仓库中
  #    初始化命令（运行 00-bootstrap 后会输出）：
  #      terraform init -backend-config=../backend.hcl
  # -------------------------------------------------------------------
  backend "s3" {}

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

# -------------------------------------------------------------------
# Bonus 网络层 — 资源与主实验相同，Backend 换成真实 AWS S3
# 目的：演示 state 存入 S3 + DynamoDB 加锁的完整流程
# -------------------------------------------------------------------

resource "random_id" "vpc" {
  byte_length = 4
}

resource "random_integer" "subnet_prefix" {
  count = length(var.availability_zones)
  min   = 10
  max   = 250
}

locals {
  vpc_id = "vpc-${random_id.vpc.hex}"

  subnet_configs = [
    for idx, az in var.availability_zones : {
      az        = az
      subnet_id = "subnet-${az}-${random_integer.subnet_prefix[idx].result}"
      cidr      = "10.${random_integer.subnet_prefix[idx].result}.0.0/24"
    }
  ]

  network_summary = join("\n", [
    for s in local.subnet_configs :
    "  ${s.az}: ${s.subnet_id}  (${s.cidr})"
  ])
}

# 将配置写入本地文件 — 演示资源创建（state 存储在 S3）
resource "local_file" "network_manifest" {
  filename = "${path.module}/network-manifest.txt"
  content  = <<-EOT
    ============================================================
     Network Layer Manifest  [S3 Backend]
    ============================================================
    Project     : ${var.project_name}
    Environment : ${var.environment}
    VPC ID      : ${local.vpc_id}
    State       : s3 bucket (see backend.hcl)

    Subnets:
    ${local.network_summary}
    ============================================================
  EOT
}

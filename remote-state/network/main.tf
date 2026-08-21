# -------------------------------------------------------------------
# 网络层 (Network Layer) — 由「基础设施团队」负责
# 职责：创建 VPC 与子网配置，通过 outputs 导出供其他层消费
# -------------------------------------------------------------------

# 生成唯一 VPC ID（模拟云平台分配的资源标识符）
resource "random_id" "vpc" {
  byte_length = 4
}

# 为每个可用区生成独立的子网编号
resource "random_integer" "subnet_prefix" {
  count = length(var.availability_zones)
  min   = 10
  max   = 250
}

locals {
  vpc_id = "vpc-${random_id.vpc.hex}"

  # 将可用区列表转换为子网配置对象列表
  subnet_configs = [
    for idx, az in var.availability_zones : {
      az        = az
      subnet_id = "subnet-${az}-${random_integer.subnet_prefix[idx].result}"
      cidr      = "10.${random_integer.subnet_prefix[idx].result}.0.0/24"
    }
  ]

  # 用于写入 manifest 文件的可读摘要
  network_summary = join("\n", [
    for s in local.subnet_configs :
    "  ${s.az}: ${s.subnet_id}  (${s.cidr})"
  ])
}

# -------------------------------------------------------------------
# 将网络清单写入共享目录 — 模拟云端资源被创建
# 🔑 真实场景中此处是 aws_vpc / azurerm_virtual_network 等资源
# -------------------------------------------------------------------
resource "local_file" "network_manifest" {
  filename = "${path.module}/../shared-state/network-manifest.txt"
  content  = <<-EOT
    ============================================================
     Network Layer Manifest
     Managed by: Infrastructure Team
    ============================================================
    Project     : ${var.project_name}
    Environment : ${var.environment}
    VPC ID      : ${local.vpc_id}

    Subnets:
    ${local.network_summary}

    State File  : shared-state/network.tfstate
    ============================================================
  EOT
}

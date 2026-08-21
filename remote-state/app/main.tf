# -------------------------------------------------------------------
# 应用层 (App Layer) — 由「应用团队」负责
# 核心演示：通过 terraform_remote_state 跨配置读取网络层输出
# 应用团队无需关心网络层如何实现，只消费其 outputs（接口契约）
# -------------------------------------------------------------------

# -------------------------------------------------------------------
# 🔑 关键资源：读取网络层的 Remote State
#    backend / config 必须与网络层的 backend 配置完全对应
# -------------------------------------------------------------------
data "terraform_remote_state" "network" {
  backend = "local"

  config = {
    path = "../shared-state/network.tfstate"
  }
}

# 为每个副本生成唯一实例 ID
resource "random_id" "app_instance" {
  count       = var.replicas
  byte_length = 3
}

locals {
  # -------------------------------------------------------------------
  # 从 Remote State 中提取网络层输出
  # 语法：data.terraform_remote_state.<名称>.outputs.<output键>
  # -------------------------------------------------------------------
  vpc_id      = data.terraform_remote_state.network.outputs.vpc_id
  subnet_ids  = data.terraform_remote_state.network.outputs.subnet_ids
  environment = data.terraform_remote_state.network.outputs.environment
  project     = data.terraform_remote_state.network.outputs.project_name

  # 将副本循环分配到可用子网（模拟调度器行为）
  instance_placements = [
    for i in range(var.replicas) : {
      instance_id = "inst-${random_id.app_instance[i].hex}"
      subnet_id   = local.subnet_ids[i % length(local.subnet_ids)]
      replica_num = i + 1
    }
  ]

  placement_summary = join("\n", [
    for p in local.instance_placements :
    "  Replica ${p.replica_num}: ${p.instance_id} → ${p.subnet_id}"
  ])
}

# -------------------------------------------------------------------
# 创建应用部署清单 — 可观察到网络层数据被正确注入
# -------------------------------------------------------------------
resource "local_file" "app_manifest" {
  filename = "${path.module}/../shared-state/app-manifest.txt"
  content  = <<-EOT
    ============================================================
     Application Deployment Manifest
     Managed by: Application Team
    ============================================================
    App Name    : ${var.app_name}
    Version     : ${var.app_version}
    Environment : ${local.environment}
    Project     : ${local.project}

    ── Infrastructure (sourced from Network Remote State) ──────
    VPC ID      : ${local.vpc_id}
    Subnets     : ${join(", ", local.subnet_ids)}

    ── Deployed Instances (${var.replicas} replicas) ────────────
    ${local.placement_summary}

    State File  : shared-state/app.tfstate
    ============================================================
  EOT
}

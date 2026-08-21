output "app_name" {
  description = "应用名称"
  value       = var.app_name
}

output "app_version" {
  description = "应用版本"
  value       = var.app_version
}

output "deployed_instances" {
  description = "已部署实例 ID 列表"
  value       = [for p in local.instance_placements : p.instance_id]
}

output "instance_placements" {
  description = "副本 → 子网分配详情"
  value = [
    for p in local.instance_placements : {
      replica   = p.replica_num
      instance  = p.instance_id
      subnet    = p.subnet_id
    }
  ]
}

# -------------------------------------------------------------------
# 透传消费到的网络层数据 — 便于在 apply 输出中直接对比验证
# -------------------------------------------------------------------
output "vpc_id_from_network" {
  description = "来自网络层 Remote State 的 VPC ID"
  value       = local.vpc_id
}

output "subnet_ids_from_network" {
  description = "来自网络层 Remote State 的子网列表"
  value       = local.subnet_ids
}

output "environment_from_network" {
  description = "来自网络层 Remote State 的环境标识"
  value       = local.environment
}

# -------------------------------------------------------------------
# 网络层输出：这是「公开 API」
# 🔑 其他层只能通过 terraform_remote_state 读取这里的值
#    不能直接访问网络层的 resource 属性 — 强制封装
# -------------------------------------------------------------------

output "vpc_id" {
  description = "VPC 唯一标识符 — 供应用层、数据库层等通过 remote_state 消费"
  value       = local.vpc_id
}

output "subnet_ids" {
  description = "所有子网 ID 列表（与可用区顺序一致）"
  value       = [for s in local.subnet_configs : s.subnet_id]
}

output "subnet_cidrs" {
  description = "所有子网 CIDR 块"
  value       = [for s in local.subnet_configs : s.cidr]
}

output "availability_zones" {
  description = "已配置的可用区列表"
  value       = var.availability_zones
}

output "environment" {
  description = "环境标识 — 透传给下游层，避免重复定义"
  value       = var.environment
}

output "project_name" {
  description = "项目名称 — 透传给下游层"
  value       = var.project_name
}

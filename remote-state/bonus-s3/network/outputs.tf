output "vpc_id" {
  description = "VPC 唯一标识符"
  value       = local.vpc_id
}

output "subnet_ids" {
  description = "所有子网 ID 列表"
  value       = [for s in local.subnet_configs : s.subnet_id]
}

output "subnet_cidrs" {
  description = "所有子网 CIDR 块"
  value       = [for s in local.subnet_configs : s.cidr]
}

output "environment" {
  description = "环境标识"
  value       = var.environment
}

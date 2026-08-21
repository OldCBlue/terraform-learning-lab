output "alb_dns_name" {
  description = "ALB 的 DNS 域名，用于浏览器访问"
  value       = module.loadbalancing.alb_dns_name
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.networking.vpc_id
}

output "asg_name" {
  description = "Auto Scaling Group 名称"
  value       = module.autoscaling.asg_name
}

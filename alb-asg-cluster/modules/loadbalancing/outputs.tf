output "alb_dns_name" {
  description = "ALB 的 DNS 域名（用于浏览器访问）"
  value       = aws_lb.web.dns_name
}

output "alb_arn" {
  description = "ALB 的 ARN"
  value       = aws_lb.web.arn
}

output "target_group_arn" {
  description = "目标组 ARN（供 ASG 关联使用）"
  value       = aws_lb_target_group.web.arn
}

output "listener_arn" {
  description = "监听器 ARN"
  value       = aws_lb_listener.http.arn
}

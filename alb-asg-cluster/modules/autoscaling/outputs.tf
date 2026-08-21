output "launch_template_id" {
  description = "启动模板 ID"
  value       = aws_launch_template.web.id
}

output "asg_name" {
  description = "Auto Scaling Group 名称"
  value       = aws_autoscaling_group.web.name
}

output "asg_arn" {
  description = "Auto Scaling Group ARN"
  value       = aws_autoscaling_group.web.arn
}

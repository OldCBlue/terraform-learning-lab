output "alb_sg_id" {
  description = "ALB 安全组 ID"
  value       = aws_security_group.alb_sg.id
}

output "ec2_sg_id" {
  description = "EC2 安全组 ID"
  value       = aws_security_group.ec2_sg.id
}

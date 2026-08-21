output "vpc_id" {
  description = "VPC 的 ID"
  value       = aws_vpc.main.id
}

output "subnet_a_id" {
  description = "可用区 a 子网 ID"
  value       = aws_subnet.subnet_a.id
}

output "subnet_c_id" {
  description = "可用区 c 子网 ID"
  value       = aws_subnet.subnet_c.id
}

output "subnet_ids" {
  description = "所有公有子网 ID 的列表"
  value       = [aws_subnet.subnet_a.id, aws_subnet.subnet_c.id]
}

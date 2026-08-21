output "state_bucket_name" {
  description = "S3 State 桶名称 — 填入 backend.hcl"
  value       = aws_s3_bucket.tfstate.bucket
}

output "dynamodb_table_name" {
  description = "DynamoDB 锁表名称 — 填入 backend.hcl"
  value       = aws_dynamodb_table.tflock.name
}

output "aws_region" {
  description = "资源所在 AWS 区域"
  value       = var.aws_region
}

# -------------------------------------------------------------------
# 输出完整的 terraform init 命令，学习者直接复制执行
# -------------------------------------------------------------------
output "network_init_command" {
  description = "在 bonus-s3/network/ 目录执行此命令完成 backend 初始化"
  value       = <<-EOT
    terraform init \
      -backend-config="bucket=${aws_s3_bucket.tfstate.bucket}" \
      -backend-config="key=lab06/network/terraform.tfstate" \
      -backend-config="region=${var.aws_region}" \
      -backend-config="dynamodb_table=${aws_dynamodb_table.tflock.name}" \
      -backend-config="encrypt=true"
  EOT
}

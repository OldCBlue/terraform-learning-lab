output "config_file_path" {
  description = "生成的配置文件完整路径"
  value       = local_file.app_config.filename
}
output "seed_content_from_data" {
  description = "从 Data Source 读取到的外部种子内容"
  value       = data.local_file.external_seed.content
}
output "database_password" {
  description = "数据库敏感密码"
  value       = var.db_password
  sensitive   = true
}

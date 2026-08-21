# -------------------------------------------------------------------
# 1. Data Source：只读查询外部系统（external_seed.txt）
# 🔑 本质：Terraform 不创建、不销毁，仅在 Refresh 阶段读取其属性！
# -------------------------------------------------------------------
data "local_file" "external_seed" {
  filename = "${path.module}/external_seed.txt"
}
# -------------------------------------------------------------------
# 2. Resource：创建动态随机字符串 (受 State 管理)
# -------------------------------------------------------------------
resource "random_string" "app_id" {
  length  = 6
  special = false
  upper   = false
}
# -------------------------------------------------------------------
# 3. Resource：创建并管理最终配置文件
# 🔑 使用标准方括号索引：local.common_tags["Project Name"]
# -------------------------------------------------------------------
resource "local_file" "app_config" {
  filename = "${path.module}/${local.file_prefix}-${random_string.app_id.result}.conf"
  content  = <<EOT
========================================
 Application Configuration File
========================================
Project Name : ${var.project_name}
Environment  : ${var.environment}
App Unique ID: ${random_string.app_id.result}
Open Ports   : ${local.ports_string}
Extracted Seed: ${data.local_file.external_seed.content}
Generated At : ${timestamp()}
	[Tags]
Project     : ${local.common_tags["Project Name"]}
Environment : ${local.common_tags["Environment"]}
ManagedBy   : ${local.common_tags["ManagedBy"]}
========================================
EOT
}

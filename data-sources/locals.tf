locals {
  file_prefix = "${var.project_name}-${var.environment}"
  # 标准 Common Tags 字典 (采用字符串 Key 以防存在空格)
  common_tags = {
    "Project Name" = var.project_name
    "Environment"  = var.environment
    "ManagedBy"    = "Terraform"
  }
  ports_string = join(", ", var.server_ports)
}

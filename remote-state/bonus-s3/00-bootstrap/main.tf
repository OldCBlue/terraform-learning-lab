locals {
  bucket_name = "terraform-state-${var.project_name}-${var.state_bucket_suffix}"
  table_name  = "terraform-lock-${var.project_name}"   # 含项目名，多项目共用账号时不冲突
}

# -------------------------------------------------------------------
# S3 Bucket — 存储 Terraform State 文件
# -------------------------------------------------------------------
resource "aws_s3_bucket" "tfstate" {
  bucket = local.bucket_name

  # force_destroy 仅限实验环境 — 生产环境删除非空桶需要先清空
  force_destroy = true
}

# 开启版本控制 — 每次 apply 都保留历史 state，可回滚
resource "aws_s3_bucket_versioning" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  versioning_configuration {
    status = "Enabled"
  }
}

# 服务端加密 — State 含敏感数据，必须加密静态存储
resource "aws_s3_bucket_server_side_encryption_configuration" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
    bucket_key_enabled = true
  }
}

# 阻止公开访问 — State 桶绝不应公开
resource "aws_s3_bucket_public_access_block" "tfstate" {
  bucket = aws_s3_bucket.tfstate.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# -------------------------------------------------------------------
# DynamoDB Table — 分布式 State 锁
# 🔑 hash key 必须叫 "LockID"，这是 Terraform s3 backend 的约定
# -------------------------------------------------------------------
resource "aws_dynamodb_table" "tflock" {
  name         = local.table_name
  billing_mode = "PAY_PER_REQUEST"   # 按需计费，实验成本极低
  hash_key     = "LockID"

  attribute {
    name = "LockID"
    type = "S"
  }
}

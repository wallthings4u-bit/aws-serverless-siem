# ==============================================================================
# 1. Raw ログ保存用 S3 バケット（Lambda①が JSON Lines を出力）
# ==============================================================================
resource "aws_s3_bucket" "raw_logs" {
  bucket        = "${local.name_prefix}-raw-${data.aws_caller_identity.current.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "raw_logs" {
  bucket = aws_s3_bucket.raw_logs.id
  versioning_configuration {
    status = "Enabled"
  }
}

#tfsec:ignore:aws-s3-encryption-customer-key FinOpsの観点からKMS固定費を回避しSSE-S3暗号化を採用
resource "aws_s3_bucket_server_side_encryption_configuration" "raw_logs" {
  bucket = aws_s3_bucket.raw_logs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "raw_logs" {
  bucket                  = aws_s3_bucket.raw_logs.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Raw生ログはコスト削減（FinOps）のため7日後に自動削除
resource "aws_s3_bucket_lifecycle_configuration" "raw_logs" {
  bucket = aws_s3_bucket.raw_logs.id

  rule {
    id     = "expire-raw-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = 7
    }
  }
}

# ==============================================================================
# 2. Data Lake S3 バケット（Lambda②が Snappy圧縮 Parquet を格納 / Athena分析用）
# ==============================================================================
resource "aws_s3_bucket" "datalake" {
  bucket        = "${local.name_prefix}-datalake-${data.aws_caller_identity.current.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_versioning" "datalake" {
  bucket = aws_s3_bucket.datalake.id
  versioning_configuration {
    status = "Enabled"
  }
}

#tfsec:ignore:aws-s3-encryption-customer-key FinOpsの観点からKMS固定費を回避しSSE-S3暗号化を採用
resource "aws_s3_bucket_server_side_encryption_configuration" "datalake" {
  bucket = aws_s3_bucket.datalake.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "datalake" {
  bucket                  = aws_s3_bucket.datalake.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# 変数（dev: 30日 / prod: 90日）に応じてParquetデータを自動削除
resource "aws_s3_bucket_lifecycle_configuration" "datalake" {
  bucket = aws_s3_bucket.datalake.id

  rule {
    id     = "expire-datalake-parquet"
    status = "Enabled"

    filter {}

    expiration {
      days = var.datalake_retention_days
    }
  }
}

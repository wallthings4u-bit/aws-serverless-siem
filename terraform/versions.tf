terraform {
  # S3ネイティブロック（use_lockfile）に対応したバージョンを指定
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.80"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }

  # 現場標準のS3リモートステート管理（DynamoDB不要の最新S3ロック方式）
  backend "s3" {
    bucket               = "tfstate-aws-serverless-siem-493309513612"
    key                  = "terraform.tfstate"
    region               = "ap-northeast-1"
    encrypt              = true
    use_lockfile         = true
    workspace_key_prefix = "envs"
  }
}

provider "aws" {
  region = var.aws_region

  # 全AWSリソースに共通タグを自動付与（FinOps・コスト管理の実務ベストプラクティス）
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.env
      ManagedBy   = "Terraform"
    }
  }
}

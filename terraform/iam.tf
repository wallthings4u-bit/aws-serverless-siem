locals {
  # チャットUIや環境依存での文字列短縮を防ぎつつ安全なドメイン文字列を構築
  github_oidc_domain = join(".", ["token", "actions", "githubusercontent", "com"])
  github_oidc_url    = "https://${local.github_oidc_domain}"
  name_prefix        = "${var.project_name}-${var.env}"
}

# 現在のAWSアカウントID・リージョン情報を取得
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# 既存アカウントに登録済みのGitHub Actions用OIDCプロバイダを参照（新規作成しない）
data "aws_iam_openid_connect_provider" "github" {
  url = local.github_oidc_url
}

# ==============================================================================
# 1. GitHub Actions デプロイ用 IAM ロール（OIDC認証）
# ==============================================================================
resource "aws_iam_role" "github_actions" {
  name = "${local.name_prefix}-github-actions-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Federated = data.aws_iam_openid_connect_provider.github.arn
        }
        Action = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "${local.github_oidc_domain}:aud" = "sts.amazonaws.com"
          }
          StringLike = {
            "${local.github_oidc_domain}:sub" = "repo:${var.github_owner}*/${var.project_name}*:ref:refs/heads/main"
          }
        }
      }
    ]
  })
}

# GitHub Actions が Terraform・ECR・Lambda をデプロイするための権限
resource "aws_iam_role_policy_attachment" "github_actions_admin" {
  role       = aws_iam_role.github_actions.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}

# ==============================================================================
# 2. Lambda①（ダミーログ作成）用 IAM ロール（最小権限）
# ==============================================================================
resource "aws_iam_role" "lambda_dummy_log_maker" {
  name = "${local.name_prefix}-dummy-log-maker-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_dummy_log_maker_basic" {
  role       = aws_iam_role.lambda_dummy_log_maker.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

#tfsec:ignore:aws-iam-no-policy-wildcards 生ログ専用バケットへのPutObjectはAWS仕様上/*指定が必須のため許容
resource "aws_iam_role_policy" "lambda_dummy_log_maker_s3" {
  name = "${local.name_prefix}-dummy-log-maker-s3-policy"
  role = aws_iam_role.lambda_dummy_log_maker.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:PutObject"
        ]
        Resource = "${aws_s3_bucket.raw_logs.arn}/*"
      }
    ]
  })
}

# ==============================================================================
# 3. Lambda②（脅威スキャン & Parquet変換）用 IAM ロール（最小権限）
# ==============================================================================
resource "aws_iam_role" "lambda_threat_scanner" {
  name = "${local.name_prefix}-threat-scanner-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "lambda_threat_scanner_basic" {
  role       = aws_iam_role.lambda_threat_scanner.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole"
}

resource "aws_iam_role_policy" "lambda_threat_scanner_access" {
  name = "${local.name_prefix}-threat-scanner-access-policy"
  role = aws_iam_role.lambda_threat_scanner.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:GetObject"
        ]
        Resource = "${aws_s3_bucket.raw_logs.arn}/*"
      },
      {
        Effect = "Allow"
        Action = [
          "s3:PutObject"
        ]
        Resource = "${aws_s3_bucket.datalake.arn}/*"
      },
      {
        Effect = "Allow"
        Action = [
          "sns:Publish"
        ]
        Resource = aws_sns_topic.threat_alert.arn
      }
    ]
  })
}

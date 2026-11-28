variable "aws_region" {
  description = "デプロイ先のAWSリージョン"
  type        = string
  default     = "ap-northeast-1"
}

variable "project_name" {
  description = "プロジェクト識別子（リソース名やタグのプレフィックスに使用）"
  type        = string
  default     = "aws-serverless-siem"
}

variable "env" {
  description = "デプロイ環境（dev または prod）"
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.env)
    error_message = "env は 'dev' または 'prod' のいずれかを指定してください。"
  }
}

variable "github_owner" {
  description = "GitHubリポジトリのオーナー名（OIDC信頼ポリシーに使用）"
  type        = string
  default     = "wallthings4u-bit"
}

variable "alert_email" {
  description = "脅威検知アラートおよびエラー通知を受け取るメールアドレス"
  type        = string
  sensitive   = true
}

variable "log_generator_schedule" {
  description = "擬似ログ生成Lambda①の定期実行スケジュール（EventBridge式）"
  type        = string
  default     = "rate(1 hour)"
}

variable "datalake_retention_days" {
  description = "Data Lake S3バケット内のParquetログ保持日数（ライフサイクル削除用）"
  type        = number
  default     = 90
}

variable "detector_image_tag" {
  description = "脅威検知Lambda②（コンテナ）のECRイメージタグ"
  type        = string
  default     = "latest"
}

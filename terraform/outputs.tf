output "raw_logs_bucket_name" {
  description = "生ログ保存用S3バケット名"
  value       = aws_s3_bucket.raw_logs.id
}

output "datalake_bucket_name" {
  description = "Parquetデータレイク用S3バケット名"
  value       = aws_s3_bucket.datalake.id
}

output "ecr_repository_url" {
  description = "Lambda②コンテナイメージ用ECRリポジトリURL"
  value       = aws_ecr_repository.threat_scanner.repository_url
}

output "dummy_log_maker_function_name" {
  description = "ダミーログ作成Lambda①の関数名"
  value       = aws_lambda_function.dummy_log_maker.function_name
}

output "threat_scanner_function_name" {
  description = "脅威スキャンLambda②の関数名"
  value       = aws_lambda_function.threat_scanner.function_name
}

output "github_actions_role_arn" {
  description = "GitHub Actions OIDC認証用IAMロールARN"
  value       = aws_iam_role.github_actions.arn
}

output "glue_database_name" {
  description = "Athena検索用Glueデータベース名"
  value       = aws_glue_catalog_database.siem.name
}

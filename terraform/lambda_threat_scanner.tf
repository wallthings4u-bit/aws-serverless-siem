# Lambda②（脅威スキャン）の実行ログを保存するCloudWatch Logsロググループ（14日保持）
resource "aws_cloudwatch_log_group" "threat_scanner" {
  name              = "/aws/lambda/${local.name_prefix}-threat-scanner"
  retention_in_days = 14
}

# Lambda関数②（ECRのコンテナイメージから起動する脅威スキャン関数）
resource "aws_lambda_function" "threat_scanner" {
  function_name = "${local.name_prefix}-threat-scanner"
  role          = aws_iam_role.lambda_threat_scanner.arn
  # ZipではなくDockerコンテナイメージとしてデプロイする指定
  package_type  = "Image"
  # ECRリポジトリのイメージURI（variables.tf のタグ変数を参照）
  image_uri     = "${aws_ecr_repository.threat_scanner.repository_url}:${var.detector_image_tag}"
  # Pandas処理やS3/SNS通信に余裕を持たせたタイムアウト・メモリ設定
  timeout       = 60
  memory_size   = 512

  environment {
    variables = {
      # 分析済みParquetファイルの保存先バケットと、脅威検知時の通知先SNSトピック
      DATALAKE_BUCKET = aws_s3_bucket.datalake.id
      SNS_TOPIC_ARN   = aws_sns_topic.threat_alert.arn
      ENVIRONMENT     = var.env
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.threat_scanner
  ]
}

# raw_logsバケットからのLambda②起動を許可するリソースベースポリシー
resource "aws_lambda_permission" "allow_s3_threat_scanner" {
  statement_id  = "AllowExecutionFromS3Bucket"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.threat_scanner.function_name
  principal     = "s3.amazonaws.com"
  # 特定のraw_logsバケットからの通知のみに限定
  source_arn    = aws_s3_bucket.raw_logs.arn
}

# raw_logsバケットにJSONファイルが作成されたらLambda②を起動するイベント通知設定
resource "aws_s3_bucket_notification" "raw_logs_notification" {
  bucket = aws_s3_bucket.raw_logs.id

  lambda_function {
    lambda_function_arn = aws_lambda_function.threat_scanner.arn
    # オブジェクト作成をすべて検知
    events              = ["s3:ObjectCreated:*"]
    filter_suffix       = ".jsonl"
  }

  # S3通知を登録する前に、Lambda側の受け入れ許可（aws_lambda_permission）を先に完了させる
  depends_on = [
    aws_lambda_permission.allow_s3_threat_scanner
  ]
}

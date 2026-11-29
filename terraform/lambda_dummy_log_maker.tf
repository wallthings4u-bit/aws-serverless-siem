# Pythonソースコードの自動Zip圧縮
data "archive_file" "dummy_log_maker_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../src/dummy_log_maker"
  output_path = "${path.module}/.build/dummy_log_maker.zip"
}

# Lambda①（ダミーログ作成）の実行ログを保存するCloudWatch Logsロググループ（14日保持）
resource "aws_cloudwatch_log_group" "dummy_log_maker" {
  name              = "/aws/lambda/${local.name_prefix}-dummy-log-maker"
  retention_in_days = 14
}

# Lambda関数①（ダミーログ作成）
resource "aws_lambda_function" "dummy_log_maker" {
  function_name    = "${local.name_prefix}-dummy-log-maker"
  role             = aws_iam_role.lambda_dummy_log_maker.arn
  handler          = "handler.lambda_handler"
  runtime          = "python3.12"
  filename         = data.archive_file.dummy_log_maker_zip.output_path
  source_code_hash = data.archive_file.dummy_log_maker_zip.output_base64sha256
  timeout          = 30
  memory_size      = 128

  environment {
    variables = {
      RAW_BUCKET_NAME = aws_s3_bucket.raw_logs.id
      ENVIRONMENT     = var.env
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.dummy_log_maker
  ]
}

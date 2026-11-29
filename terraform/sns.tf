# ==============================================================================
# 1. 脅威検知・システム異常通知用 SNS トピック
# ==============================================================================

#tfsec:ignore:aws-sns-topic-encryption-use-cmk FinOpsの観点からKMS固定費を回避しAWSマネージドキーを採用
resource "aws_sns_topic" "threat_alert" {
  name              = "${local.name_prefix}-threat-alert"
  kms_master_key_id = "alias/aws/sns"
}

# 指定されたメールアドレスへの通知購読設定
resource "aws_sns_topic_subscription" "email_alert" {
  topic_arn = aws_sns_topic.threat_alert.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# ==============================================================================
# 2. Lambda 実行エラー監視（CloudWatch Alarm → SNS通知）
# ==============================================================================
resource "aws_cloudwatch_metric_alarm" "dummy_log_maker_error_alarm" {
  alarm_name          = "${local.name_prefix}-dummy-log-maker-error"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  alarm_description   = "ダミーログ作成Lambda①で実行エラーが発生しました。"
  alarm_actions       = [aws_sns_topic.threat_alert.arn]
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.dummy_log_maker.function_name
  }
}

resource "aws_cloudwatch_metric_alarm" "threat_scanner_error_alarm" {
  alarm_name          = "${local.name_prefix}-threat-scanner-error"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  alarm_description   = "脅威スキャンLambda②で実行エラーが発生しました。"
  alarm_actions       = [aws_sns_topic.threat_alert.arn]
  treat_missing_data  = "notBreaching"

  dimensions = {
    FunctionName = aws_lambda_function.threat_scanner.function_name
  }
}

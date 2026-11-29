# タイマー本体（いつアラームを鳴らすか）
resource "aws_cloudwatch_event_rule" "dummy_log_maker_schedule" {
  name                = "${local.name_prefix}-dummy-log-maker-schedule"
  # 説明文
  description         = "Trigger dummy log maker Lambda every hour"
  # 定期実行スケジュール（variables.tf の値を参照）
  schedule_expression = var.log_generator_schedule
}

# アラームが鳴ったら誰を起こすか
resource "aws_cloudwatch_event_target" "dummy_log_maker_target" {
  rule      = aws_cloudwatch_event_rule.dummy_log_maker_schedule.name
  # このターゲット設定の識別ID
  target_id = "DummyLogMakerLambda"
  # 呼び出す対象（dummy_log_maker）のARNを指定
  arn       = aws_lambda_function.dummy_log_maker.arn
}

# Lambdaのアクセス許可設定（aws_lambda_permission）を新規作成
resource "aws_lambda_permission" "allow_eventbridge_dummy_log_maker" {
  # 許可ルール自体に付ける一意の名前(ID)
  statement_id  = "AllowExecutionFromEventBridge"
  # Lambda関数を実行
  action        = "lambda:InvokeFunction"
  # 対象となるLambdaの名前
  function_name = aws_lambda_function.dummy_log_maker.function_name
  # どのAWSサービスに許可を与えるか
  principal     = "events.amazonaws.com"
  # どのタイマー（EventBridgeルール）からの呼び出しに限定するか
  source_arn    = aws_cloudwatch_event_rule.dummy_log_maker_schedule.arn
}

data "archive_file" "webhook_receiver" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/webhook_receiver"
  output_path = "${path.module}/../lambda/webhook_receiver.zip"
}

resource "aws_lambda_function" "webhook_receiver" {
  function_name = "${var.project_name}-webhook-receiver"
  role          = aws_iam_role.webhook_receiver.arn
  handler       = "handler.handler"
  runtime       = "python3.12"
  timeout       = 10
  memory_size   = 128

  filename         = data.archive_file.webhook_receiver.output_path
  source_code_hash = data.archive_file.webhook_receiver.output_base64sha256

  environment {
    variables = {
      WEBHOOK_SECRET_PARAM_NAME = aws_ssm_parameter.webhook_secret.name
      SCORING_QUEUE_URL         = aws_sqs_queue.scoring_queue.id
    }
  }

  depends_on = [aws_cloudwatch_log_group.webhook_receiver]
}

resource "aws_lambda_permission" "apigw_invoke_webhook_receiver" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.webhook_receiver.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.webhook_api.execution_arn}/*/*"
}

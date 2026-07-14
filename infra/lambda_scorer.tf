data "archive_file" "scorer" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/scorer"
  output_path = "${path.module}/../lambda/scorer.zip"
}

resource "aws_lambda_function" "scorer" {
  function_name = "${var.project_name}-scorer"
  role          = aws_iam_role.scorer.arn
  handler       = "handler.handler"
  runtime       = "python3.12"
  timeout       = 30
  memory_size   = 128

  filename         = data.archive_file.scorer.output_path
  source_code_hash = data.archive_file.scorer.output_base64sha256

  environment {
    variables = {
      GITHUB_PAT_PARAM_NAME = aws_ssm_parameter.github_pat.name
      RESULTS_TABLE_NAME    = aws_dynamodb_table.results.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.scorer]
}

resource "aws_lambda_event_source_mapping" "scoring_queue_to_scorer" {
  event_source_arn = aws_sqs_queue.scoring_queue.arn
  function_name    = aws_lambda_function.scorer.arn
  batch_size       = 1
}

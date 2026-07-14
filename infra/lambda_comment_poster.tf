data "archive_file" "comment_poster" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda/comment_poster"
  output_path = "${path.module}/../lambda/comment_poster.zip"
}

resource "aws_lambda_function" "comment_poster" {
  function_name = "${var.project_name}-comment-poster"
  role          = aws_iam_role.comment_poster.arn
  handler       = "handler.handler"
  runtime       = "python3.12"
  timeout       = 10
  memory_size   = 128

  filename         = data.archive_file.comment_poster.output_path
  source_code_hash = data.archive_file.comment_poster.output_base64sha256

  environment {
    variables = {
      GITHUB_PAT_PARAM_NAME = aws_ssm_parameter.github_pat.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.comment_poster]
}

resource "aws_lambda_event_source_mapping" "results_stream_to_comment_poster" {
  event_source_arn  = aws_dynamodb_table.results.stream_arn
  function_name     = aws_lambda_function.comment_poster.arn
  starting_position = "LATEST"
  batch_size        = 1
}

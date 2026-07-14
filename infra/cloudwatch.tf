resource "aws_cloudwatch_log_group" "webhook_receiver" {
  name              = "/aws/lambda/${var.project_name}-webhook-receiver"
  retention_in_days = var.lambda_log_retention_days
}

resource "aws_cloudwatch_log_group" "scorer" {
  name              = "/aws/lambda/${var.project_name}-scorer"
  retention_in_days = var.lambda_log_retention_days
}

resource "aws_cloudwatch_log_group" "comment_poster" {
  name              = "/aws/lambda/${var.project_name}-comment-poster"
  retention_in_days = var.lambda_log_retention_days
}

resource "aws_sns_topic" "alerts" {
  name = "${var.project_name}-alerts"
}

resource "aws_cloudwatch_metric_alarm" "dlq_has_messages" {
  alarm_name          = "${var.project_name}-dlq-not-empty"
  alarm_description   = "A scoring message failed processing (SQS max receives exceeded) and landed in the DLQ."
  namespace           = "AWS/SQS"
  metric_name         = "ApproximateNumberOfMessagesVisible"
  statistic           = "Maximum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.scoring_dlq.name
  }

  alarm_actions = [aws_sns_topic.alerts.arn]
}

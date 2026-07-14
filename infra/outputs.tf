output "webhook_url" {
  description = "URL to configure as the GitHub webhook payload URL."
  value       = "${aws_apigatewayv2_stage.default.invoke_url}webhook"
}

output "results_table_name" {
  description = "DynamoDB table holding scoring results."
  value       = aws_dynamodb_table.results.name
}

output "scoring_queue_url" {
  value = aws_sqs_queue.scoring_queue.id
}

output "scoring_dlq_url" {
  value = aws_sqs_queue.scoring_dlq.id
}

output "alerts_sns_topic_arn" {
  description = "Subscribe an email or other endpoint here to be notified when the DLQ has messages."
  value       = aws_sns_topic.alerts.arn
}

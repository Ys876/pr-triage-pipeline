resource "aws_sqs_queue" "scoring_dlq" {
  name                      = "${var.project_name}-scoring-dlq"
  message_retention_seconds = 1209600 # 14 days, the max
}

resource "aws_sqs_queue" "scoring_queue" {
  name                       = "${var.project_name}-scoring-queue"
  visibility_timeout_seconds = 60
  message_retention_seconds  = 345600 # 4 days

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.scoring_dlq.arn
    maxReceiveCount     = var.dlq_max_receive_count
  })
}

resource "aws_sqs_queue_redrive_allow_policy" "scoring_dlq_allow" {
  queue_url = aws_sqs_queue.scoring_dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.scoring_queue.arn]
  })
}

# One IAM role + inline policy per Lambda function, each scoped to
# exactly what that function does. No shared or broad role. See the
# comment above each policy for why it needs exactly those permissions
# and nothing more.

data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# --- webhook-receiver -------------------------------------------------
# Verifies the signature (reads one SSM secret) and enqueues one message
# (sends to one queue). No DynamoDB access, no GitHub API access, no
# access to the other secret (github-pat) at all.

resource "aws_iam_role" "webhook_receiver" {
  name               = "${var.project_name}-webhook-receiver"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_role_policy" "webhook_receiver" {
  name = "${var.project_name}-webhook-receiver-policy"
  role = aws_iam_role.webhook_receiver.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Logs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.webhook_receiver.arn}:*"
      },
      {
        Sid      = "SendToScoringQueue"
        Effect   = "Allow"
        Action   = "sqs:SendMessage"
        Resource = aws_sqs_queue.scoring_queue.arn
      },
      {
        Sid      = "ReadWebhookSecret"
        Effect   = "Allow"
        Action   = "ssm:GetParameter"
        Resource = aws_ssm_parameter.webhook_secret.arn
      },
      {
        Sid      = "DecryptWebhookSecret"
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = data.aws_kms_alias.ssm.target_key_arn
      }
    ]
  })
}

# --- scorer -------------------------------------------------------------
# Consumes its own queue, calls the GitHub API to list changed files
# (needs github-pat, not webhook-secret), writes one row per PR event to
# the results table. No SSM access to the webhook secret, no DynamoDB
# stream/read access beyond PutItem.

resource "aws_iam_role" "scorer" {
  name               = "${var.project_name}-scorer"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_role_policy" "scorer" {
  name = "${var.project_name}-scorer-policy"
  role = aws_iam_role.scorer.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Logs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.scorer.arn}:*"
      },
      {
        Sid      = "ConsumeScoringQueue"
        Effect   = "Allow"
        Action   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes"]
        Resource = aws_sqs_queue.scoring_queue.arn
      },
      {
        Sid      = "WriteResults"
        Effect   = "Allow"
        Action   = "dynamodb:PutItem"
        Resource = aws_dynamodb_table.results.arn
      },
      {
        Sid      = "ReadGithubPat"
        Effect   = "Allow"
        Action   = "ssm:GetParameter"
        Resource = aws_ssm_parameter.github_pat.arn
      },
      {
        Sid      = "DecryptGithubPat"
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = data.aws_kms_alias.ssm.target_key_arn
      }
    ]
  })
}

# --- comment-poster -------------------------------------------------------
# Reads new items off the results table's stream and posts to GitHub.
# No SQS access, no DynamoDB write access, nothing beyond stream read
# and the one secret it needs to authenticate to the GitHub API.

resource "aws_iam_role" "comment_poster" {
  name               = "${var.project_name}-comment-poster"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_role_policy" "comment_poster" {
  name = "${var.project_name}-comment-poster-policy"
  role = aws_iam_role.comment_poster.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid      = "Logs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = "${aws_cloudwatch_log_group.comment_poster.arn}:*"
      },
      {
        Sid    = "ReadResultsStream"
        Effect = "Allow"
        Action = [
          "dynamodb:GetRecords",
          "dynamodb:GetShardIterator",
          "dynamodb:DescribeStream"
        ]
        Resource = aws_dynamodb_table.results.stream_arn
      },
      {
        # dynamodb:ListStreams does not support resource-level
        # permissions in IAM (AWS requires Resource = "*" for this one
        # action); it's still a single read-only, discovery-only
        # action, not a broadened grant of stream or table access.
        Sid      = "ListStreamsForDiscovery"
        Effect   = "Allow"
        Action   = "dynamodb:ListStreams"
        Resource = "*"
      },
      {
        Sid      = "ReadGithubPat"
        Effect   = "Allow"
        Action   = "ssm:GetParameter"
        Resource = aws_ssm_parameter.github_pat.arn
      },
      {
        Sid      = "DecryptGithubPat"
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = data.aws_kms_alias.ssm.target_key_arn
      }
    ]
  })
}

variable "project_name" {
  description = "Name prefix used for all resources created by this stack."
  type        = string
  default     = "pr-triage-pipeline"
}

variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "us-east-1"
}

variable "target_repos" {
  description = <<-EOT
    GitHub repos (owner/name) this pipeline is configured to receive
    webhooks from and post comments to. Defaults to this repo itself
    (a self-hosted demo: PRs opened against this repo get scored).
    Change this to point at a different personal repo instead.
  EOT
  type        = list(string)
  default     = ["Ys876/pr-triage-pipeline"]
}

variable "sensitive_path_patterns" {
  description = "Path substrings/globs that trigger the sensitive-path score bonus."
  type        = list(string)
  default = [
    "auth/",
    "payments/",
    "infra/",
    "migrations/",
    "*.tf",
    "*iam*",
    "*secret*",
  ]
}

variable "dlq_max_receive_count" {
  description = "Number of SQS delivery attempts before a message is moved to the DLQ."
  type        = number
  default     = 3
}

variable "lambda_log_retention_days" {
  description = "CloudWatch Logs retention for all three Lambda functions."
  type        = number
  default     = 14
}

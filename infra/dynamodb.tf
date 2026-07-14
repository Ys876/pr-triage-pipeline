resource "aws_dynamodb_table" "results" {
  name         = "${var.project_name}-results"
  billing_mode = "PAY_PER_REQUEST" # on-demand, free-tier friendly at this volume

  hash_key  = "pr_id"
  range_key = "timestamp"

  attribute {
    name = "pr_id"
    type = "S"
  }

  attribute {
    name = "timestamp"
    type = "S"
  }

  stream_enabled   = true
  stream_view_type = "NEW_IMAGE"
}

# Values below are placeholders. Terraform provisions these parameters
# but deliberately does not manage their real secret values, those are
# set once, out of band, via `aws ssm put-parameter --overwrite` (see
# README setup steps). `lifecycle.ignore_changes` stops a later
# `terraform apply` from reverting a manually-set secret back to the
# placeholder, and keeps real secret values out of both the committed
# Terraform code and (after the first manual overwrite) out of anything
# Terraform itself writes to state on subsequent applies.

resource "aws_ssm_parameter" "webhook_secret" {
  name  = "/${var.project_name}/webhook-secret"
  type  = "SecureString"
  value = "REPLACE_ME"

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "github_pat" {
  name  = "/${var.project_name}/github-pat"
  type  = "SecureString"
  value = "REPLACE_ME"

  lifecycle {
    ignore_changes = [value]
  }
}

# SSM SecureString parameters are encrypted with this AWS-managed key by
# default. Each Lambda that reads a secret needs kms:Decrypt on it, in
# addition to ssm:GetParameter, granted explicitly (not implicitly) to
# keep each function's policy self-contained and auditable.
data "aws_kms_alias" "ssm" {
  name = "alias/aws/ssm"
}

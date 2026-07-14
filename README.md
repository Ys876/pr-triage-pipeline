# pr-triage-pipeline

An event-driven AWS pipeline that scores incoming GitHub pull requests on
size, spread, and sensitive-path risk, and posts the score back as a PR
comment.

## What this is

This is a demonstration of an event-driven AWS architecture (API
Gateway, SQS, Lambda, DynamoDB, IAM, Terraform, CloudWatch), built to
practice designing a real, production-shaped pipeline end to end:
webhook ingestion, signature verification, queueing with a dead-letter
queue, async processing, persistence, a feedback loop back to the
triggering system, infrastructure as code, least-privilege IAM, and
basic observability.

The PR-scoring logic is intentionally simple, a size/spread/sensitive-path
heuristic, so the pipeline has something concrete to process end to end.
It is not positioned as a replacement for or a competitor to existing
AI-powered PR review tools (CodeRabbit, Greptile, GitHub Copilot's PR
summaries, and similar), which do meaningfully more sophisticated
analysis of the actual code changes. This project's value is the
pipeline architecture, not the scoring algorithm.

It runs against the author's own repos as a working demo, not as a
publicly installed tool with other users. There is no GitHub Marketplace
listing, no OAuth installation flow, and no multi-tenant support.

## Architecture

```
GitHub PR event (opened / synchronize)
  -> GitHub webhook
  -> API Gateway (HTTP API)
  -> Lambda: webhook-receiver
       - verifies the GitHub webhook signature (HMAC-SHA256 over the
         raw body, secret read from SSM Parameter Store)
       - on a valid signature, extracts additions/deletions/changed-file
         count already present in the webhook payload and pushes them
         to SQS
  -> SQS queue (+ DLQ with a redrive policy)
  -> Lambda: scorer
       - calls the GitHub REST API to list the PR's changed file paths
         (the webhook payload only has a file *count*, not the paths,
         and the sensitive-path check needs the paths)
       - computes the risk/size score
       - writes one result row to DynamoDB
  -> DynamoDB table (on-demand billing, stream enabled)
  -> Lambda: comment-poster
       - triggered by the DynamoDB stream on new-item (INSERT) events
       - posts a PR comment via the GitHub REST API with the score,
         priority label, and breakdown
  -> CloudWatch alarm on DLQ ApproximateNumberOfMessagesVisible > 0
       -> SNS topic (subscribe your own endpoint to get notified)
```

**Design note on where the GitHub API call happens:** `webhook-receiver`
only reads fields already present in the raw webhook payload and never
calls the GitHub API itself, so its IAM role stays limited to sending
one SQS message and reading one SSM secret (the webhook secret), and it
responds to GitHub quickly. `scorer` is the one function that calls
`GET /repos/{repo}/pulls/{number}/files` to get the changed-file paths,
since it's the function that actually runs the scoring formula and
needs those paths as an input; that also means it's the one holding
read access to the GitHub PAT, alongside `comment-poster`.

## Scoring formula

From the GitHub PR API (`additions`, `deletions`, `changed_files`
count, and changed file paths):

- **Size (0-50):** `min(50, (additions + deletions) / 10)`
- **Spread (0-25):** `min(25, files_changed * 3)`
- **Sensitive path (0-25):** `+25` if any changed file matches a
  configurable pattern list (default: `auth/`, `payments/`, `infra/`,
  `migrations/`, `*.tf`, `*iam*`, `*secret*`)

Priority: **0-30 Low**, **31-65 Medium**, **66-100 High**. The posted PR
comment shows the numeric score, priority label, and the three-part
breakdown.

## Repo layout

```
pr-triage-pipeline/
├── README.md
├── infra/                      # Terraform, one file per concern
│   ├── main.tf, variables.tf, outputs.tf
│   ├── api_gateway.tf, sqs.tf, dynamodb.tf, ssm.tf, cloudwatch.tf
│   ├── iam.tf                  # one role + policy per Lambda
│   ├── lambda_webhook.tf, lambda_scorer.tf, lambda_comment_poster.tf
├── lambda/
│   ├── webhook_receiver/       # signature verify -> SQS
│   ├── scorer/                 # GitHub API + scoring.py + -> DynamoDB
│   └── comment_poster/         # DynamoDB stream -> GitHub comment
├── tests/
└── .github/workflows/
    ├── test.yml                # pytest on every push
    └── terraform.yml           # fmt / init / validate / plan only
```

## IAM

Each Lambda has its own role and inline policy in `infra/iam.tf`, scoped
to only what that function does:

| Function | Can do |
|---|---|
| `webhook-receiver` | Send to the scoring SQS queue; read+decrypt the webhook secret |
| `scorer` | Receive/delete from the scoring queue; `PutItem` on the results table; read+decrypt the GitHub PAT |
| `comment-poster` | Read the results table's DynamoDB Stream; read+decrypt the GitHub PAT |

No function has access to a secret or an AWS resource it doesn't need.
`comment-poster` cannot write to DynamoDB or touch SQS at all.

## Setup

### Prerequisites

- An AWS account and the AWS CLI configured locally with credentials
  that can create the resources above.
- [Terraform](https://developer.hashicorp.com/terraform) >= 1.5.
- Python 3.12 (for running tests locally; Lambda code only uses the
  standard library plus `boto3`, which the Lambda runtime provides, so
  no extra dependencies are packaged into the deployed zips).

### 1. Create the two secrets GitHub needs

**Webhook secret**: any random string, used to verify that incoming
webhook requests actually came from GitHub:

```bash
openssl rand -hex 32
```

**GitHub PAT**: create a
[fine-grained personal access token](https://github.com/settings/personal-access-tokens/new)
scoped to only the 1-2 target repos, with **Pull requests: Read and
write** permission and nothing else. This must be created through the
GitHub UI; it can't be generated from the CLI.

### 2. Provision the infrastructure

```bash
cd infra
terraform init
terraform plan
terraform apply
```

This creates the SSM parameters with a `REPLACE_ME` placeholder value
(Terraform provisions the parameters but deliberately does not manage
their real secret values, see the comment in `infra/ssm.tf`).

### 3. Populate the real secret values

```bash
aws ssm put-parameter \
  --name /pr-triage-pipeline/webhook-secret \
  --type SecureString \
  --value "<the openssl-generated value from step 1>" \
  --overwrite

aws ssm put-parameter \
  --name /pr-triage-pipeline/github-pat \
  --type SecureString \
  --value "<the fine-grained PAT from step 1>" \
  --overwrite
```

### 4. Configure the GitHub webhook

On the target repo (Settings -> Webhooks -> Add webhook):

- **Payload URL:** the `webhook_url` Terraform output
- **Content type:** `application/json`
- **Secret:** the same value used in step 3
- **Events:** "Let me select individual events" -> Pull requests only

By default this pipeline targets `Ys876/pr-triage-pipeline` itself (see
`target_repos` in `infra/variables.tf`), so opening a PR against this
repo is enough to see it work end to end. Change that variable to point
at a different personal repo instead if you'd rather not self-host.

## Testing

```bash
pip install -r requirements-dev.txt   # pytest, boto3
pytest tests/ -v
```

Covers:
- The scoring formula: a small single-file PR scores Low, a large
  multi-file PR scores High, and a small PR that touches `infra/main.tf`
  scores at least Medium purely from the sensitive-path bonus.
- Webhook signature verification: a correctly signed payload is
  accepted and queued, a tampered payload with a mismatched signature
  is rejected with 401 and never reaches SQS.

```bash
cd infra
terraform fmt -check
terraform validate
terraform plan
```

`terraform apply` is a manual step, run locally with your own AWS
credentials, never from CI (see the comment in
`.github/workflows/terraform.yml`).

**End-to-end verification:** open a real PR against the target repo and
confirm a comment appears with the expected score and breakdown within
a few seconds of opening it.

## Deferred, not built here

- Tree-sitter/AST-aware structural PR analysis (this is the version
  that would have a genuine competitive point against real PR-review
  tools, but it's a separate, larger project).
- A public GitHub App / Marketplace listing, multi-tenant OAuth.
- A remote Terraform state backend (local state is fine for a
  single-operator project).

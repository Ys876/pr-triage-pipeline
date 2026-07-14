"""Verifies a GitHub webhook signature and forwards PR metadata to SQS.

Design note: this function only reads fields already present in the raw
webhook payload (additions/deletions/changed_files counts). It does not
call the GitHub API to list individual changed file paths. That call
(needed for the sensitive-path check) is made by the scorer function
instead, since scorer is the one that actually runs the scoring formula
and needs those paths as an input. Keeping this function's job to
"verify signature, extract cheap fields, enqueue" lets its IAM role stay
narrow (SQS send-message plus read of exactly one SSM parameter, the
webhook secret) and keeps webhook response latency low, which matters
because GitHub expects a fast response to a webhook delivery.
"""

import hashlib
import hmac
import json
import os

import boto3

_ssm_client = boto3.client("ssm")
_sqs_client = boto3.client("sqs")

_webhook_secret_cache = None

RELEVANT_ACTIONS = {"opened", "synchronize"}


def _get_webhook_secret() -> str:
    global _webhook_secret_cache
    if _webhook_secret_cache is None:
        param_name = os.environ["WEBHOOK_SECRET_PARAM_NAME"]
        response = _ssm_client.get_parameter(Name=param_name, WithDecryption=True)
        _webhook_secret_cache = response["Parameter"]["Value"]
    return _webhook_secret_cache


def _signature_is_valid(raw_body: bytes, signature_header: str, secret: str) -> bool:
    if not signature_header or not signature_header.startswith("sha256="):
        return False
    expected = hmac.new(secret.encode("utf-8"), raw_body, hashlib.sha256).hexdigest()
    provided = signature_header[len("sha256=") :]
    return hmac.compare_digest(expected, provided)


def _extract_raw_body(event: dict) -> bytes:
    body = event.get("body", "") or ""
    if event.get("isBase64Encoded"):
        import base64

        return base64.b64decode(body)
    return body.encode("utf-8")


def _get_header(headers: dict, name: str) -> str:
    # API Gateway HTTP API (v2) lowercases header names.
    return headers.get(name.lower(), "")


def handler(event, context):  # noqa: ARG001
    headers = event.get("headers") or {}
    raw_body = _extract_raw_body(event)
    signature = _get_header(headers, "X-Hub-Signature-256")

    secret = _get_webhook_secret()
    if not _signature_is_valid(raw_body, signature, secret):
        return {"statusCode": 401, "body": json.dumps({"error": "invalid signature"})}

    payload = json.loads(raw_body)
    action = payload.get("action")

    if action not in RELEVANT_ACTIONS or "pull_request" not in payload:
        return {"statusCode": 200, "body": json.dumps({"status": "ignored", "action": action})}

    pr = payload["pull_request"]
    message = {
        "repo": payload["repository"]["full_name"],
        "pr_number": pr["number"],
        "additions": pr["additions"],
        "deletions": pr["deletions"],
        "changed_files": pr["changed_files"],
    }

    _sqs_client.send_message(
        QueueUrl=os.environ["SCORING_QUEUE_URL"],
        MessageBody=json.dumps(message),
    )

    return {"statusCode": 202, "body": json.dumps({"status": "queued"})}

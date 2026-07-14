import hashlib
import hmac
import json
import os
import sys
from pathlib import Path
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lambda" / "webhook_receiver"))

os.environ.setdefault("WEBHOOK_SECRET_PARAM_NAME", "/pr-triage-pipeline/webhook-secret")
os.environ.setdefault("SCORING_QUEUE_URL", "https://sqs.example.com/123456789/scoring-queue")
os.environ.setdefault("AWS_DEFAULT_REGION", "us-east-1")

SECRET = "test-webhook-secret"

PR_PAYLOAD = {
    "action": "opened",
    "repository": {"full_name": "Ys876/pr-triage-pipeline"},
    "pull_request": {
        "number": 7,
        "additions": 12,
        "deletions": 3,
        "changed_files": 2,
    },
}


def _sign(body: bytes, secret: str) -> str:
    digest = hmac.new(secret.encode("utf-8"), body, hashlib.sha256).hexdigest()
    return f"sha256={digest}"


def _make_event(body: bytes, signature: str) -> dict:
    return {
        "headers": {"x-hub-signature-256": signature},
        "body": body.decode("utf-8"),
        "isBase64Encoded": False,
    }


def test_valid_signature_is_accepted_and_queues_message():
    import handler

    handler._webhook_secret_cache = None
    body = json.dumps(PR_PAYLOAD).encode("utf-8")
    event = _make_event(body, _sign(body, SECRET))

    fake_ssm = MagicMock()
    fake_ssm.get_parameter.return_value = {"Parameter": {"Value": SECRET}}
    fake_sqs = MagicMock()

    with patch.object(handler, "_ssm_client", fake_ssm), patch.object(handler, "_sqs_client", fake_sqs):
        response = handler.handler(event, None)

    assert response["statusCode"] == 202
    fake_sqs.send_message.assert_called_once()


def test_tampered_payload_with_mismatched_signature_is_rejected():
    import handler

    handler._webhook_secret_cache = None
    body = json.dumps(PR_PAYLOAD).encode("utf-8")
    valid_signature = _sign(body, SECRET)

    tampered_body = json.dumps({**PR_PAYLOAD, "action": "closed"}).encode("utf-8")
    event = _make_event(tampered_body, valid_signature)

    fake_ssm = MagicMock()
    fake_ssm.get_parameter.return_value = {"Parameter": {"Value": SECRET}}
    fake_sqs = MagicMock()

    with patch.object(handler, "_ssm_client", fake_ssm), patch.object(handler, "_sqs_client", fake_sqs):
        response = handler.handler(event, None)

    assert response["statusCode"] == 401
    fake_sqs.send_message.assert_not_called()

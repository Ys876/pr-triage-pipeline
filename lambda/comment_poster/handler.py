"""DynamoDB-stream-triggered: posts a PR comment with the score once a
new scoring result lands in the results table.

Only handles INSERT events; MODIFY/REMOVE are ignored since results are
write-once per scoring run (each PR event produces one new row rather
than updating an existing one).
"""

import json
import os
import urllib.request

import boto3
from boto3.dynamodb.types import TypeDeserializer

_ssm_client = boto3.client("ssm")
_deserializer = TypeDeserializer()

_github_pat_cache = None

PRIORITY_EMOJI = {"Low": "🟢", "Medium": "🟡", "High": "🔴"}


def _get_github_pat() -> str:
    global _github_pat_cache
    if _github_pat_cache is None:
        param_name = os.environ["GITHUB_PAT_PARAM_NAME"]
        response = _ssm_client.get_parameter(Name=param_name, WithDecryption=True)
        _github_pat_cache = response["Parameter"]["Value"]
    return _github_pat_cache


def _deserialize_image(image: dict) -> dict:
    return {key: _deserializer.deserialize(value) for key, value in image.items()}


def _format_comment(item: dict) -> str:
    priority = item["tag"]
    emoji = PRIORITY_EMOJI.get(priority, "")
    breakdown = item.get("breakdown", {})
    return (
        f"### {emoji} PR Triage Score: {item['score']} ({priority})\n\n"
        f"| Component | Points |\n"
        f"|---|---|\n"
        f"| Size | {breakdown.get('size', '0')} |\n"
        f"| Spread | {breakdown.get('spread', '0')} |\n"
        f"| Sensitive path | {breakdown.get('sensitive_path', '0')} |\n\n"
        f"_Automated triage score from a demo pipeline "
        f"([pr-triage-pipeline](https://github.com/{item['repo']})). "
        f"Not a substitute for review._"
    )


def _post_comment(repo: str, pr_number, body: str) -> None:
    url = f"https://api.github.com/repos/{repo}/issues/{pr_number}/comments"
    payload = json.dumps({"body": body}).encode("utf-8")
    request = urllib.request.Request(
        url,
        data=payload,
        method="POST",
        headers={
            "Authorization": f"Bearer {_get_github_pat()}",
            "Accept": "application/vnd.github+json",
            "Content-Type": "application/json",
            "User-Agent": "pr-triage-pipeline",
        },
    )
    with urllib.request.urlopen(request, timeout=10) as response:  # noqa: S310
        response.read()


def handler(event, context):  # noqa: ARG001
    for record in event["Records"]:
        if record["eventName"] != "INSERT":
            continue

        new_image = record["dynamodb"].get("NewImage")
        if not new_image:
            continue

        item = _deserialize_image(new_image)
        comment_body = _format_comment(item)
        _post_comment(item["repo"], item["pr_number"], comment_body)

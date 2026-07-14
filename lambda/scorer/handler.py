"""SQS-triggered: fetches changed file paths from GitHub, scores the PR,
and writes the result to DynamoDB.

This is the one function that calls the GitHub API to list changed file
paths (needed for the sensitive-path check), since it's the function
that owns the scoring formula and needs that data as an input. See
webhook_receiver/handler.py for the reasoning behind not making that
call at ingestion time.
"""

import json
import os
from datetime import datetime, timezone

import boto3
import urllib.request

from scoring import score_pull_request

_ssm_client = boto3.client("ssm")
_dynamodb = boto3.resource("dynamodb")

_github_pat_cache = None


def _get_github_pat() -> str:
    global _github_pat_cache
    if _github_pat_cache is None:
        param_name = os.environ["GITHUB_PAT_PARAM_NAME"]
        response = _ssm_client.get_parameter(Name=param_name, WithDecryption=True)
        _github_pat_cache = response["Parameter"]["Value"]
    return _github_pat_cache


def _fetch_changed_file_paths(repo: str, pr_number: int) -> list:
    # Demo scope: first page (up to 100 files) is enough for a handful of
    # PRs/day against 1-2 personal repos; pagination is not implemented.
    url = f"https://api.github.com/repos/{repo}/pulls/{pr_number}/files?per_page=100"
    request = urllib.request.Request(
        url,
        headers={
            "Authorization": f"Bearer {_get_github_pat()}",
            "Accept": "application/vnd.github+json",
            "User-Agent": "pr-triage-pipeline",
        },
    )
    with urllib.request.urlopen(request, timeout=10) as response:  # noqa: S310
        files = json.loads(response.read())
    return [f["filename"] for f in files]


def _write_result(repo: str, pr_number: int, breakdown, table):
    timestamp = datetime.now(timezone.utc).isoformat()
    table.put_item(
        Item={
            "pr_id": f"{repo}#{pr_number}",
            "timestamp": timestamp,
            "repo": repo,
            "pr_number": pr_number,
            "tag": breakdown.priority,
            "score": str(breakdown.total),
            "breakdown": {
                "size": str(breakdown.size),
                "spread": str(breakdown.spread),
                "sensitive_path": str(breakdown.sensitive_path),
            },
        }
    )


def handler(event, context):  # noqa: ARG001
    table = _dynamodb.Table(os.environ["RESULTS_TABLE_NAME"])

    for record in event["Records"]:
        message = json.loads(record["body"])
        repo = message["repo"]
        pr_number = message["pr_number"]

        changed_paths = _fetch_changed_file_paths(repo, pr_number)

        breakdown = score_pull_request(
            additions=message["additions"],
            deletions=message["deletions"],
            files_changed=message["changed_files"],
            changed_paths=changed_paths,
        )

        _write_result(repo, pr_number, breakdown, table)

"""Pure scoring logic for PR risk/size triage.

Kept dependency-free and importable without boto3 so it can be unit
tested in isolation from the Lambda runtime and AWS SDK.
"""

import fnmatch
from dataclasses import dataclass
from typing import Iterable

DEFAULT_SENSITIVE_PATH_PATTERNS = (
    "auth/",
    "payments/",
    "infra/",
    "migrations/",
    "*.tf",
    "*iam*",
    "*secret*",
)

LOW_MAX = 30
MEDIUM_MAX = 65


@dataclass(frozen=True)
class ScoreBreakdown:
    size: float
    spread: float
    sensitive_path: float
    total: float
    priority: str


def _matches_sensitive_path(path: str, patterns: Iterable[str]) -> bool:
    path_lower = path.lower()
    for pattern in patterns:
        pattern_lower = pattern.lower()
        if "*" in pattern_lower:
            if fnmatch.fnmatch(path_lower, pattern_lower):
                return True
        elif pattern_lower in path_lower:
            return True
    return False


def _priority_for_total(total: float) -> str:
    if total <= LOW_MAX:
        return "Low"
    if total <= MEDIUM_MAX:
        return "Medium"
    return "High"


def score_pull_request(
    additions: int,
    deletions: int,
    files_changed: int,
    changed_paths: Iterable[str],
    sensitive_path_patterns: Iterable[str] = DEFAULT_SENSITIVE_PATH_PATTERNS,
) -> ScoreBreakdown:
    """Score a PR on size, spread, and sensitive-path touch.

    Formula is fixed by design (see README): size and spread scale with
    diff volume, and touching a sensitive path adds a flat penalty
    regardless of how small the diff otherwise is.
    """
    size_score = min(50.0, (additions + deletions) / 10)
    spread_score = min(25.0, files_changed * 3)
    sensitive_score = (
        25.0
        if any(_matches_sensitive_path(path, sensitive_path_patterns) for path in changed_paths)
        else 0.0
    )

    total = size_score + spread_score + sensitive_score

    return ScoreBreakdown(
        size=size_score,
        spread=spread_score,
        sensitive_path=sensitive_score,
        total=total,
        priority=_priority_for_total(total),
    )

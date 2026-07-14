import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "lambda" / "scorer"))

from scoring import score_pull_request  # noqa: E402


def test_small_single_file_pr_is_low():
    result = score_pull_request(
        additions=5,
        deletions=0,
        files_changed=1,
        changed_paths=["README.md"],
    )
    assert result.priority == "Low"
    assert result.sensitive_path == 0.0


def test_large_multi_file_pr_is_high():
    changed_paths = [f"src/module_{i}.py" for i in range(20)]
    result = score_pull_request(
        additions=800,
        deletions=200,
        files_changed=20,
        changed_paths=changed_paths,
    )
    assert result.priority == "High"
    assert result.size == 50.0
    assert result.spread == 25.0


def test_small_pr_touching_sensitive_infra_path_is_at_least_medium():
    result = score_pull_request(
        additions=10,
        deletions=10,
        files_changed=2,
        changed_paths=["infra/main.tf", "infra/variables.tf"],
    )
    assert result.sensitive_path == 25.0
    assert result.priority in ("Medium", "High")
    assert result.total > 30

"""Publish an independently verified repair for a current same-repository PR."""
import base64
import datetime as dt
import importlib
import json
import re
import sys

repair = importlib.import_module("ci-format-repair")
PREFIX = "hermes/ci-pr-"
REPO_ID = 1092253666


def current(pr, sha, run_id, attempt):
    source = repair.api(f"pulls/{pr}")
    if not (
        source["state"] == "open" and not source["draft"]
        and source["head"]["sha"] == sha
        and source["head"]["repo"]["id"] == REPO_ID
        and source["base"]["repo"]["id"] == REPO_ID
        and source["base"]["ref"] == "main"
        and not source["head"]["ref"].startswith(("hermes/", "codex/hermes-"))
    ):
        return None
    rows = repair.api(repair.query(
        f"actions/workflows/{repair.WORKFLOW}/runs", event="pull_request",
        head_sha=sha, per_page=100,
    ))
    if rows["total_count"] > len(rows["workflow_runs"]):
        return None
    runs = [
        row for row in rows["workflow_runs"]
        if row["head_sha"] == sha and row["head_repository"]["id"] == REPO_ID
        and any(link["number"] == pr and link["base"]["ref"] == "main"
                and link["base"]["repo"]["id"] == REPO_ID
                and link["head"]["repo"]["id"] == REPO_ID
                for link in row["pull_requests"])
    ]
    if not runs:
        return None
    run = max(runs, key=lambda row: row["id"])
    if (
        (run["id"], run["run_attempt"]) != (run_id, attempt)
        or run["status"] != "completed" or run["conclusion"] != "failure"
        or dt.datetime.fromisoformat(run["updated_at"])
        < dt.datetime.now(dt.timezone.utc) - dt.timedelta(days=31)
    ):
        return None
    return run


def publish(pr, sha, run_id, attempt):
    branch = f"{PREFIX}{pr}-{sha[:16]}"
    if repair.api(repair.query("pulls", state="all", head=f"rurusasu:{branch}", per_page=1)):
        return "A repair PR already exists for this source head."
    run = current(pr, sha, run_id, attempt)
    if not run or not repair.one_lint_failure(run):
        return "No independently verifiable formatting failure; propose a fix for review."
    patch = repair.candidate(sha)
    if patch is None:
        return "No independently verified one-file repair."
    tree, path, fixed = patch
    if repair.api(f"git/matching-refs/heads/{branch}"):
        return "Repair branch already exists; no overwrite."
    blob = repair.api("git/blobs", dict(content=base64.b64encode(fixed).decode(), encoding="base64"))
    update = repair.api("git/trees", dict(base_tree=tree, tree=[
        dict(path=path, mode="100644", type="blob", sha=blob["sha"])
    ]))
    commit = repair.api("git/commits", dict(
        message="style(nix): apply verified nixfmt repair", tree=update["sha"], parents=[sha]
    ))
    if not current(pr, sha, run_id, attempt):
        return "Source PR or CI attempt changed; no branch published."
    repair.api("git/refs", dict(ref=f"refs/heads/{branch}", sha=commit["sha"]))
    created = repair.api("pulls", dict(
        title=f"Apply verified formatting repair for #{pr}",
        head=branch, base="main", draft=False,
        body=f"Alternative to #{pr}; contains its source changes plus an independently "
             f"verified formatting-only patch. Do not merge both.\n\n"
             f"Source head: `{sha}`\n"
             f"Source CI: https://github.com/{repair.REPO}/actions/runs/{run_id}/attempts/{attempt}",
    ))
    if created["head"]["sha"] != commit["sha"] or created["base"]["ref"] != "main":
        raise RuntimeError("Unexpected repair PR metadata.")
    return f"Opened repair PR #{created['number']}."


def main():
    try:
        for line in sys.stdin:
            row = json.loads(line)
            pr, run_id, attempt = (row[key] for key in ("pr", "run", "attempt"))
            sha = row["head"]
            if not re.fullmatch(r"[0-9a-f]{40}", sha) or not all(
                type(value) is int and value > 0 for value in (pr, run_id, attempt)
            ):
                raise ValueError("Malformed CI candidate.")
            result = publish(pr, sha, run_id, attempt)
            if result.startswith("Opened "):
                print(result)
                break
    except (RuntimeError, OSError, ValueError, TypeError, KeyError, TimeoutError) as error:
        print(f"Repair publication stopped ({type(error).__name__}).", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

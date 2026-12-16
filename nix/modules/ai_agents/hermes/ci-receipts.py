"""Read-only GitHub CI receipt sweep, shared by Hermes webhook and fallback cron."""

import datetime as dt
import json
import os
from pathlib import Path
import re
import sqlite3
import urllib.parse
import urllib.request

REPO = "rurusasu/dotfiles"
WORKFLOWS = (278219157, 278208661)  # Chezmoi CI, Bootstrap CI
API = f"https://api.github.com/repos/{REPO}/actions"
RETENTION = dt.timedelta(days=31)  # Includes GitHub's 30-day rerun window.
UTC = dt.timezone.utc


def timestamp(value):
    return dt.datetime.fromisoformat(value.replace("Z", "+00:00"))


def github_get(path):
    req = urllib.request.Request(
        f"{API}/{path}",
        headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": "dotfiles-hermes-ci-notify",
        },
    )
    with urllib.request.urlopen(req, timeout=12) as response:
        return json.load(response)


def github_attempt(run_id, attempt):
    return github_get(f"runs/{run_id}/attempts/{attempt}")


def github_runs(since):
    for workflow in WORKFLOWS:
        for page in range(1, 11):
            query = urllib.parse.urlencode(
                dict(branch="main", event="push", created=f">={since.date()}", per_page=100, page=page)
            )
            report = github_get(f"workflows/{workflow}/runs?{query}")
            if report["total_count"] > 1000:
                raise RuntimeError("GitHub's workflow run search limit was exceeded")
            rows = report["workflow_runs"]
            yield from rows
            if len(rows) < 100 or page * 100 >= report["total_count"]:
                break
        else:
            raise RuntimeError("GitHub's workflow run pagination did not complete")


def trusted(row):
    rid, nth = row["id"], row["run_attempt"]
    return (
        type(rid) is int and type(nth) is int and min(rid, nth) > 0
        and row["workflow_id"] in WORKFLOWS
        and row["event"] == "push" and row["head_branch"] == "main"
        and (row.get("head_repository") or {}).get("full_name") == REPO
        and re.fullmatch(r"[0-9a-f]{40}", row["head_sha"])
    )


def sweep(path, now, get_runs=github_runs, get_attempt=github_attempt):
    with sqlite3.connect(path, timeout=4) as db:
        db.execute("CREATE TABLE IF NOT EXISTS baseline (id INTEGER PRIMARY KEY CHECK(id=1), since TEXT)")
        db.execute("""CREATE TABLE IF NOT EXISTS receipts (
            repo TEXT, run_id INTEGER, attempt INTEGER, sha TEXT, outcome TEXT, seen_at TEXT,
            PRIMARY KEY (repo, run_id, attempt)
        )""")
        db.execute("INSERT OR IGNORE INTO baseline VALUES (1, ?)", (now.isoformat(),))
        db.commit()  # Record first boot even when no result is reachable yet.
        since = max(timestamp(db.execute("SELECT since FROM baseline WHERE id=1").fetchone()[0]),
                    now - RETENTION)

        latest = {}
        for row in get_runs(now - RETENTION):
            rid, nth = row["id"], row["run_attempt"]
            if not trusted(row):
                continue
            if rid not in latest or nth > latest[rid]["run_attempt"]:
                latest[rid] = row

        seen = set(db.execute("SELECT run_id, attempt FROM receipts WHERE repo=?", (REPO,)))
        recovered = []
        for rid, newest in latest.items():
            if timestamp(newest["updated_at"]) <= since:
                continue
            current = newest["run_attempt"]
            for nth in range(current, 0, -1):
                # Only write receipts after the preceding missing attempts have been checked.
                if (rid, nth) in seen:
                    break
                row = newest if nth == current else get_attempt(rid, nth)
                if not trusted(row) or (row["id"], row["run_attempt"], row["head_sha"], row["workflow_id"]) != (
                    rid, nth, newest["head_sha"], newest["workflow_id"]
                ):
                    raise RuntimeError("GitHub workflow attempt did not match the trusted run")
                if timestamp(row["updated_at"]) <= since:
                    break
                if row["status"] == "completed" and row["conclusion"] in {"success", "failure"}:
                    recovered.append(row)

        notifications = []
        for row in sorted(recovered, key=lambda v: timestamp(v["updated_at"])):
            rid, nth, sha, result = (row[k] for k in ("id", "run_attempt", "head_sha", "conclusion"))
            added = db.execute("INSERT OR IGNORE INTO receipts VALUES (?, ?, ?, ?, ?, ?)",
                               (REPO, rid, nth, sha, result, now.isoformat())).rowcount
            if added:
                notifications.append(f"{result}: {sha[:12]} · #{rid} (attempt {nth}) "
                                     f"https://github.com/{REPO}/actions/runs/{rid}")
        db.execute("DELETE FROM receipts WHERE seen_at < ?", ((now - RETENTION).isoformat(),))
        return notifications


if __name__ == "__main__":
    os.umask(0o077)
    profile = Path(os.environ["HERMES_HOME"]).resolve(strict=True)
    for message in sweep(profile / "ci-receipts.sqlite3", dt.datetime.now(UTC)):
        print(message)

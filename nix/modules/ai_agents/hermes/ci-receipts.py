"""Read-only Chezmoi CI receipt sweep, shared by Hermes webhook and fallback cron."""

import datetime as dt
import json
import os
from pathlib import Path
import re
import sqlite3
import urllib.parse
import urllib.request

REPO = "rurusasu/dotfiles"
WORKFLOW = 278219157  # Chezmoi CI
API = f"https://api.github.com/repos/{REPO}/actions/workflows/{WORKFLOW}/runs"
RETENTION = dt.timedelta(days=31)  # Includes GitHub's 30-day rerun window.
UTC = dt.timezone.utc


def timestamp(value):
    return dt.datetime.fromisoformat(value.replace("Z", "+00:00"))


def github_runs(since):
    for page in range(1, 11):
        query = urllib.parse.urlencode(
            dict(branch="main", event="push", created=f">={since.date()}", per_page=100, page=page)
        )
        req = urllib.request.Request(
            f"{API}?{query}",
            headers={
                "Accept": "application/vnd.github+json",
                "User-Agent": "dotfiles-hermes-ci-notify",
            },
        )
        with urllib.request.urlopen(req, timeout=12) as response:
            report = json.load(response)
        if report["total_count"] > 1000:
            raise RuntimeError("GitHub's workflow run search limit was exceeded")
        rows = report["workflow_runs"]
        yield from rows
        if len(rows) < 100 or page * 100 >= report["total_count"]:
            return
    raise RuntimeError("GitHub's workflow run pagination did not complete")


def sweep(path, now, get_runs=github_runs):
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
            if (
                type(rid) is not int or type(nth) is not int or min(rid, nth) < 1
                or row["workflow_id"] != WORKFLOW
                or row["event"] != "push" or row["head_branch"] != "main"
                or (row.get("head_repository") or {}).get("full_name") != REPO
                or not re.fullmatch(r"[0-9a-f]{40}", row["head_sha"])
            ):
                continue
            if rid not in latest or nth > latest[rid]["run_attempt"]:
                latest[rid] = row

        notifications = []
        for row in sorted(latest.values(), key=lambda v: v["updated_at"]):
            if (row["status"] != "completed" or row["conclusion"] not in {"success", "failure"}
                    or timestamp(row["updated_at"]) <= since):
                continue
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

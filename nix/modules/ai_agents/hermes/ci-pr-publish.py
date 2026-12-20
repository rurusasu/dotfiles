"""Find failed Actions jobs and publish repairs against their exact source commits."""
import argparse
import base64
import importlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time

github = importlib.import_module("ci-format-repair")
DIRECTORY = Path(__file__).resolve().parent
ENABLED = DIRECTORY / "dotfiles-ci-publish.enabled"
STATE = DIRECTORY / ".ci-pr-scan.json"
REPO_ID = 1092253666
FAILURES = {"failure", "timed_out", "action_required", "startup_failure", "stale"}


def pages(path, key=None, **filters):
    page = 1
    while True:
        response = github.api(github.query(path, **filters, per_page=100, page=page))
        rows = response[key] if key else response
        yield from rows
        if len(rows) < 100:
            return
        page += 1


def eligible(source):
    author = source["user"]
    return (
        source["state"] == "open" and author["login"] == "rurusasu"
        and author["id"] == 36875744 and author["type"] == "User"
        and (source["head"]["repo"] or {}).get("id") == REPO_ID
        and source["base"]["repo"]["id"] == REPO_ID
        and source["base"]["ref"] == "main"
    )


def failures(pr, head):
    latest = {}
    for run in pages("actions/runs", "workflow_runs", event="pull_request", head_sha=head):
        if (run["head_sha"] != head or (run["head_repository"] or {}).get("id") != REPO_ID
                or not any(link["number"] == pr and link["base"]["ref"] == "main"
                           and link["base"]["repo"]["id"] == link["head"]["repo"]["id"] == REPO_ID
                           for link in run["pull_requests"])):
            continue
        workflow = run["workflow_id"]
        if workflow not in latest or run["id"] > latest[workflow]["id"]:
            latest[workflow] = run

    for run in latest.values():
        if run["status"] == "completed" and run["conclusion"] not in FAILURES:
            continue
        rid, attempt = run["id"], run["run_attempt"]
        found = False
        for job in pages(f"actions/runs/{rid}/attempts/{attempt}/jobs", "jobs"):
            if (job["run_id"] == rid and job["head_sha"] == head and job["run_attempt"] == attempt
                    and job["status"] == "completed" and job["conclusion"] in FAILURES):
                found = True
                yield dict(pr=pr, head=head, run=rid, attempt=attempt, job=job["id"])
        # A workflow can fail before GitHub creates a job.
        if not found and run["status"] == "completed" and run["conclusion"] in FAILURES:
            yield dict(pr=pr, head=head, run=rid, attempt=attempt, job=0)


def branch_for(pr, head):
    return f"hermes/ci-pr-{pr}-{head[:16]}"


def scan():
    previous = json.loads(STATE.read_text()) if STATE.exists() else {}
    now = int(time.time())
    review = now - previous.get("review", 0) >= 900
    sources = [p for p in pages("pulls", state="open") if eligible(p)]
    branches = {p["head"]["ref"]: p["number"] for p in sources}
    rows = []
    for source in sources:
        pr, head = source["number"], source["head"]["sha"]
        alternative = branches.get(branch_for(pr, head))
        try:
            failed = list(failures(pr, head))
        except (RuntimeError, subprocess.TimeoutExpired):
            # A failed lookup for one PR must not swallow another PR's new jobs.
            print(json.dumps(dict(pr=pr, scan_failed=True)))
            rows.extend(row for row in previous.get("jobs", []) if row["pr"] == pr)
            continue
        for row in failed:
            rows.append(row)
            if row not in previous.get("jobs", []) or (review and not alternative):
                print(json.dumps(dict(row, publish=ENABLED.is_file(), repair_pr=alternative)))
    if review and sources and (DIRECTORY / "dotfiles-ci-merge.enabled").is_file():
        print(json.dumps(dict(review_merge_readiness=True)))
    state = dict(jobs=rows, review=now if review else previous["review"])
    with tempfile.NamedTemporaryFile(dir=DIRECTORY, mode="w", delete=False) as f:
        json.dump(state, f)
    os.replace(f.name, STATE)


def require_current(row):
    pr, head = row["pr"], row["head"]
    source = github.api(f"pulls/{pr}")
    if (not eligible(source) or source["head"]["sha"] != head
            or row not in failures(pr, head)):
        raise ValueError("Source PR or failed job is no longer current.")


def git(root, *args, data=None):
    # No inherited Git settings, hooks, local checkout, or credentials.
    result = subprocess.run(
        ["git", "-C", root, "-c", "core.hooksPath=/dev/null", *args],
        env=dict(PATH=os.environ["PATH"], HOME=root, GIT_CONFIG_NOSYSTEM="1",
                 GIT_CONFIG_GLOBAL="/dev/null", GIT_TERMINAL_PROMPT="0"),
        input=data, capture_output=True, timeout=90,
    )
    if result.returncode:
        raise ValueError(f"git {args[0]} failed. Check the pinned source and patch.")
    return result.stdout


def fetch(root, head):
    git(root, "init", "--quiet")
    git(root, "fetch", "--quiet", "--no-tags", "--depth=1",
        f"https://github.com/{github.REPO}.git", head)


def patched_tree(root, head, patch):
    fetch(root, head)
    git(root, "read-tree", head)
    git(root, "apply", "--cached", "--whitespace=error", "-", data=patch)
    git(root, "diff", "--cached", "--check", head)
    changes = git(root, "diff-index", "--cached", "--raw", "--no-renames",
                  "--no-abbrev", "-z", head).split(b"\0")
    if not changes[0]:
        raise ValueError("Empty repair.")
    entries = []
    for metadata, name in zip(changes[::2], changes[1::2]):
        before, mode, _, oid, action = metadata.decode().lstrip(":").split()
        if action == "D":
            mode, blob = before, None
        elif mode == "160000":
            blob = oid
        else:
            content = git(root, "cat-file", "blob", oid)
            blob = github.api("git/blobs", dict(
                content=base64.b64encode(content).decode(), encoding="base64"
            ))["sha"]
        entries.append(dict(path=name.decode(), mode=mode, sha=blob,
                            type="commit" if mode == "160000" else "blob"))
    base = git(root, "rev-parse", f"{head}^{{tree}}").decode().strip()
    tree = github.api("git/trees", dict(base_tree=base, tree=entries))["sha"]
    if tree != git(root, "write-tree").decode().strip():
        raise ValueError("Published tree does not match the checked patch.")
    return tree


def publish(row):
    if not ENABLED.is_file():
        raise ValueError("Publication disabled.")
    pr, head = row["pr"], row["head"]
    branch = branch_for(pr, head)
    existing = github.api(github.query("pulls", state="all", head=f"rurusasu:{branch}", per_page=1))
    if existing:
        print(f"Repair PR #{existing[0]['number']} already exists.")
        return
    with tempfile.TemporaryDirectory(prefix="hermes-publish-") as root:
        tree = patched_tree(root, head, sys.stdin.buffer.read())
    # Recover a successful ref creation followed by an interrupted PR request.
    refs = github.api(f"git/matching-refs/heads/{branch}")
    ref = next((r for r in refs if r["ref"] == f"refs/heads/{branch}"), None)
    if ref:
        commit = github.api(f"git/commits/{ref['object']['sha']}")
        if commit["tree"]["sha"] != tree or [p["sha"] for p in commit["parents"]] != [head]:
            raise ValueError("Existing repair branch differs. No overwrite.")
    else:
        commit = github.api("git/commits", dict(
            message=f"fix(ci): repair failed checks for #{pr}", tree=tree, parents=[head]
        ))
        require_current(row)
        if not ENABLED.is_file():
            raise ValueError("Publication disabled.")
        github.api("git/refs", dict(ref=f"refs/heads/{branch}", sha=commit["sha"]))
    require_current(row)
    if not ENABLED.is_file() or github.api(f"git/ref/heads/{branch}")["object"]["sha"] != commit["sha"]:
        raise ValueError("Publication disabled or repair branch changed.")
    url = f"https://github.com/{github.REPO}/actions/runs/{row['run']}"
    created = github.api("pulls", dict(
        title=f"Repair CI for #{pr}", head=branch, base="main", draft=False,
        body=f"Alternative to #{pr} with its changes and a CI repair. Merge only one.\n\n"
             f"Source head: `{head}`\n\n[Failing attempt]({url}/attempts/{row['attempt']})"
             f" · Job `{row['job']}`\n\nCheck the new CI results before merging.",
    ))
    if created["head"]["sha"] != commit["sha"] or created["base"]["ref"] != "main":
        raise ValueError("Unexpected repair PR metadata.")
    print(f"Opened repair PR #{created['number']} at {commit['sha']}.")


def main():
    parser = argparse.ArgumentParser()
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("scan")
    for name in ("prepare", "publish"):
        command = commands.add_parser(name)
        command.add_argument("pr", type=int)
        command.add_argument("head")
        command.add_argument("run", type=int)
        command.add_argument("attempt", type=int)
        command.add_argument("job", type=int)
    row = vars(parser.parse_args())
    action = row.pop("command")
    if action == "scan":
        return scan()
    if (not re.fullmatch(r"[0-9a-f]{40}", row["head"])
            or min(row["pr"], row["run"], row["attempt"]) < 1 or row["job"] < 0):
        raise ValueError("Malformed CI candidate.")
    require_current(row)
    if action == "publish":
        return publish(row)
    root = tempfile.mkdtemp(prefix="hermes-repair-")
    fetch(root, row["head"])
    git(root, "checkout", "--quiet", "--detach", row["head"])
    print(root)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, ValueError, OSError, subprocess.TimeoutExpired) as error:
        sys.exit(str(error))

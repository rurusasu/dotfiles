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
AUDIT = DIRECTORY / "ci-pr-audit.jsonl"
REPO_ID = 1092253666
FAILURES = {"failure", "timed_out", "action_required", "startup_failure", "stale"}


def audit(event, row, **extra):
    record = dict(event=event, at=time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                  **row, **extra)
    try:
        line = (json.dumps(record, separators=(",", ":")) + "\n").encode()
        fd = os.open(AUDIT, os.O_WRONLY | os.O_CREAT | os.O_APPEND | os.O_NOFOLLOW, 0o600)
        try:
            if os.write(fd, line) != len(line):
                raise OSError("Incomplete audit write.")
            os.fsync(fd)
        finally:
            os.close(fd)
    except OSError as error:
        print(f"CI audit record unavailable: {error}", file=sys.stderr)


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
        and source["base"]["ref"] == "main" and source["head"]["ref"] != "main"
    )


def failures(source):
    pr, head = source["number"], source["head"]["sha"]
    latest = {}
    for run in pages("actions/runs", "workflow_runs", event="pull_request", head_sha=head):
        if (run["head_sha"] != head or run["head_branch"] != source["head"]["ref"]
                or (run["head_repository"] or {}).get("id") != REPO_ID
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


def scan():
    previous = json.loads(STATE.read_text()) if STATE.exists() else {}
    now = int(time.time())
    review = now - previous.get("review", 0) >= 900
    sources = [p for p in pages("pulls", state="open") if eligible(p)]
    rows = []
    for source in sources:
        pr = source["number"]
        try:
            failed = list(failures(source))
        except (RuntimeError, subprocess.TimeoutExpired):
            # A failed lookup for one PR must not swallow another PR's new jobs.
            print(json.dumps(dict(pr=pr, scan_failed=True)))
            rows.extend(row for row in previous.get("jobs", []) if row["pr"] == pr)
            continue
        for row in failed:
            rows.append(row)
            if row not in previous.get("jobs", []) or review:
                print(json.dumps(dict(row, publish=ENABLED.is_file())))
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
            or row not in failures(source)):
        raise ValueError("Source PR or failed job is no longer current.")
    return source["head"]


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


def publish(row, source):
    if not ENABLED.is_file():
        raise ValueError("Publication disabled.")
    pr, head = row["pr"], row["head"]
    with tempfile.TemporaryDirectory(prefix="hermes-publish-") as root:
        tree = patched_tree(root, head, sys.stdin.buffer.read())
    message = (f"fix(ci): repair failed checks for #{pr}\n\n"
               f"Hermes-CI-Run: {row['run']}\n"
               f"Hermes-CI-Attempt: {row['attempt']}\n"
               f"Hermes-CI-Job: {row['job']}")
    commit = github.api("git/commits", dict(message=message, tree=tree, parents=[head]))
    sha = commit["sha"]
    if (not github.SHA.fullmatch(sha) or sha == "0" * 40
            or commit["tree"]["sha"] != tree or [p["sha"] for p in commit["parents"]] != [head]):
        raise ValueError("Unexpected repair commit.")

    branch = source["ref"]
    if require_current(row)["ref"] != branch or not ENABLED.is_file():
        raise ValueError("Source branch changed or publication disabled.")
    # GitHub checks beforeOid atomically, including if the branch was reset or deleted.
    update = dict(name=f"refs/heads/{branch}", beforeOid=head, afterOid=sha, force=False)
    request = dict(
        query="mutation($input: UpdateRefsInput!) { updateRefs(input: $input) { clientMutationId } }",
        variables=dict(input=dict(repositoryId=source["repo"]["node_id"],
                                  refUpdates=[update], clientMutationId=sha)),
    )
    result = json.loads(github.command(
        ["gh", "api", "--hostname", "github.com", "graphql", "--input", "-"],
        json.dumps(request).encode(),
    ))
    if result.get("errors") or result["data"]["updateRefs"]["clientMutationId"] != sha:
        raise ValueError("Could not confirm the source branch update.")
    audit("published", row, repair=sha)
    print(f"Updated #{pr} on {branch} from {head} to {sha}.")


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
    source = require_current(row)
    if action == "publish":
        return publish(row, source)
    root = tempfile.mkdtemp(prefix="hermes-repair-")
    fetch(root, row["head"])
    git(root, "checkout", "--quiet", "--detach", row["head"])
    audit("prepared", row)
    print(root)


if __name__ == "__main__":
    try:
        main()
    except (RuntimeError, ValueError, OSError, subprocess.TimeoutExpired) as error:
        sys.exit(str(error))

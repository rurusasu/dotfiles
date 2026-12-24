"""Bounded, opt-in WSL CI repair. Only a verified one-file nixfmt patch is writable."""
import base64
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import urllib.parse

REPO = "rurusasu/dotfiles"
WORKFLOW = 278208661
PREFIX = "hermes/ci-format-"
SHA = re.compile(r"[0-9a-f]{40}")
SOURCE = re.compile(r"nix/modules/(?:[a-zA-Z0-9_-]+/)*[a-zA-Z0-9_-]+\.nix")


def command(args, data=None):
    result = subprocess.run(args, input=data, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                            timeout=25, check=False)
    if result.returncode:
        # API and subprocess errors must not echo response bodies or raw CI output.
        raise RuntimeError(f"{Path(args[0]).name} failed ({result.returncode})")
    return result.stdout


def api(path, body=None):
    args = ["gh", "api", "--hostname", "github.com", f"repos/{REPO}/{path}"]
    if body is not None:
        args += ["--method", "POST", "--input", "-"]
    return json.loads(command(args, json.dumps(body).encode() if body is not None else None))


def query(path, **values):
    return f"{path}?{urllib.parse.urlencode(values)}"


def tip():
    return api("git/ref/heads/main")["object"]["sha"]


def valid(run, sha, baseline):
    return (
        run.get("workflow_id") == WORKFLOW and run.get("event") == "push"
        and run.get("head_branch") == "main" and run.get("head_sha") == sha
        and (run.get("head_repository") or {}).get("full_name") == REPO
        and run.get("status") == "completed" and run.get("conclusion") == "failure"
        and type(run.get("id")) is int and run["id"] > 0
        and type(run.get("run_attempt")) is int and run["run_attempt"] > 0
        and dt.datetime.fromisoformat(run["updated_at"].replace("Z", "+00:00")) > baseline
    )


def format_bytes(original):
    if not original or len(original) > 65536 or b"\0" in original:
        return None
    fixed = command(["nixfmt", "-"], original)
    if fixed == original or not fixed or len(fixed) > 65536:
        return None
    if fixed != command(["nixfmt", "-"], fixed):
        return None
    # Nix parses the input to a canonical AST without evaluating the expression.
    before = command(["nix-instantiate", "--parse", "-"], original)
    after = command(["nix-instantiate", "--parse", "-"], fixed)
    return fixed if before == after else None


def candidate(sha):
    row = api(f"commits/{sha}")
    files = row["files"]
    if row["sha"] != sha or len(files) >= 100:
        return None
    changed = []
    for f in files:
        path = f["filename"]
        if (f["status"] != "modified" or not SOURCE.fullmatch(path)
                or path.startswith(("nix/modules/ai_agents/", "nix/modules/formatters/"))):
            continue
        file = api(query(f"contents/{urllib.parse.quote(path, safe='/')}", ref=sha))
        if (file["type"] != "file" or file["sha"] != f["sha"]
                or file["encoding"] != "base64" or file["size"] > 65536):
            return None
        original = base64.b64decode(file["content"])
        oid = hashlib.sha1(f"blob {len(original)}\0".encode() + original).hexdigest()
        if len(original) != file["size"] or oid != file["sha"]:
            return None
        fixed = format_bytes(original)
        if fixed is not None:
            changed.append((path, fixed, oid))
        if len(changed) > 1:
            return None
    if len(changed) == 1:
        tree = row["commit"]["tree"]["sha"]
        path, fixed, oid = changed[0]
        # Confirm the target is a normal, non-executable file, not a link.
        for part in path.split("/"):
            match = [e for e in api(f"git/trees/{tree}")["tree"] if e["path"] == part]
            if len(match) != 1:
                return None
            entry = match[0]
            tree = entry["sha"]
        if entry["mode"] == "100644" and entry["type"] == "blob" and entry["sha"] == oid:
            return row["commit"]["tree"]["sha"], path, fixed
    return None


def newest(sha):
    rows = api(query(f"actions/workflows/{WORKFLOW}/runs", branch="main",
                     event="push", head_sha=sha, per_page=5))["workflow_runs"]
    return rows[0] if rows else {}


def one_lint_failure(run):
    rid, attempt = run["id"], run["run_attempt"]
    jobs = api(f"actions/runs/{rid}/attempts/{attempt}/jobs?per_page=100")
    if jobs["total_count"] > len(jobs["jobs"]):
        return False
    failures = {job["name"] for job in jobs["jobs"] if job["conclusion"] == "failure"}
    if "Lint" not in failures or failures - {"Lint", "Complete"}:
        return False
    lint = [job for job in jobs["jobs"] if job["name"] == "Lint"]
    if len(lint) != 1 or [
        step["name"] for step in lint[0]["steps"] if step["conclusion"] == "failure"
    ] != ["Run shared static checks"]:
        return False
    job_id = lint[0]["id"]
    if type(job_id) is not int or job_id < 1:
        return False
    logs = command(["gh", "api", "--hostname", "github.com",
                    f"repos/{REPO}/actions/jobs/{job_id}/logs"])
    # A literal classifier only; do not act on commands or suggestions in logs.
    return b"unexpected changes detected, --fail-on-change is enabled" in logs


def process(baseline, publish=False):
    sha = tip()
    if not SHA.fullmatch(sha):
        raise RuntimeError("unexpected main ref")
    run = newest(sha)
    if not valid(run, sha, baseline) or not one_lint_failure(run):
        return "No eligible Bootstrap Lint failure."
    # A deterministic formatter gate is used, not instructions from logs or comments.
    patch = candidate(sha)
    if patch is None:
        return "No verified single-file Nix formatting repair."
    tree, path, fixed = patch
    branch = PREFIX + sha[:16]
    prs = api(query("pulls", state="all", head=f"rurusasu:{branch}", per_page=10))
    if prs:
        return "The repair branch already has a pull request."
    opened = api("pulls?state=open&per_page=100")
    if len(opened) >= 100 or any((p["head"].get("ref") or "").startswith(PREFIX) for p in opened):
        return "A Hermes format PR is already open (or the list is incomplete)."
    if api(f"git/matching-refs/heads/{branch}"):
        return "Repair ref already exists without a PR; no overwrite."
    if not publish:
        return f"Dry run: verified formatting-only patch for {path}."
    ref_run = newest(sha)
    if (tip() != sha or not valid(ref_run, sha, baseline)
            or (ref_run["id"], ref_run["run_attempt"]) != (run["id"], run["run_attempt"])):
        return "Main or CI attempt changed during verification."
    blob = api("git/blobs", dict(content=base64.b64encode(fixed).decode(), encoding="base64"))
    update = api("git/trees", dict(base_tree=tree, tree=[
        dict(path=path, mode="100644", type="blob", sha=blob["sha"])
    ]))
    commit = api("git/commits", dict(message="style(nix): apply nixfmt", tree=update["sha"],
                                     parents=[sha]))
    last = newest(sha)
    if (tip() != sha or not valid(last, sha, baseline)
            or (last["id"], last["run_attempt"]) != (run["id"], run["run_attempt"])):
        return "Main or CI attempt changed before publishing."
    api("git/refs", dict(ref=f"refs/heads/{branch}", sha=commit["sha"]))
    pr = api("pulls", dict(
        title="style(nix): apply nixfmt after CI failure", head=branch, base="main", draft=False,
        body=f"Applies nixfmt to `{path}` only. The local formatter is idempotent and "
             "the parsed Nix expression is unchanged. Other CI checks may still fail. No auto-merge.\n\n"
             f"Source: https://github.com/{REPO}/actions/runs/{run['id']}/attempts/{run['run_attempt']}",
    ))
    if pr["draft"] or pr["head"]["sha"] != commit["sha"] or pr["base"]["ref"] != "main":
        raise RuntimeError("GitHub returned unexpected PR metadata")
    return f"Opened {pr['html_url']}"


def main():
    state = Path(os.environ["STATE_DIRECTORY"])
    baseline_path = state / "baseline"
    if not baseline_path.exists():
        with baseline_path.open("x") as out:
            out.write(dt.datetime.now(dt.timezone.utc).isoformat())
    baseline = dt.datetime.fromisoformat(baseline_path.read_text())
    try:
        print(process(baseline, publish=os.environ.get("HERMES_CI_REPAIR_PUBLISH") == "1"))
    except (RuntimeError, OSError, ValueError, KeyError, subprocess.TimeoutExpired) as error:
        print(f"CI repair stopped safely ({type(error).__name__}).", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

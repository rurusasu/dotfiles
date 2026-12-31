#!/usr/bin/env bats

setup() {
  export HOME="$BATS_TEST_TMPDIR" HERMES_HOME="$BATS_TEST_TMPDIR/.hermes"
  export PATH="$BATS_TEST_TMPDIR:$PATH"
  scripts="$HERMES_HOME/scripts"
  mkdir -m 700 "$HERMES_HOME" "$scripts"
  cp "$BATS_TEST_DIRNAME/../../../nix/modules/ai_agents/hermes/"{ci-pr-candidates.sh,ci-pr-publish.py,ci-format-repair.py} "$scripts/"
  cat >"$BATS_TEST_TMPDIR/gh" <<'STUB'
#!/usr/bin/env python3
import json
import re
import sys
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

repo = {"id": 1092253666, "node_id": "dotfiles", "full_name": "rurusasu/dotfiles"}
owner = {"login": "rurusasu", "id": 36875744, "type": "User"}
refs = {1: "codex/hermes-fix", 2: "hermes/ci-pr-9-abc", 3: "feature/other"}

def pr(n):
    return dict(number=n, state="open", draft=n == 2, base=dict(repo=repo, ref="main"),
                head=dict(repo=repo, sha=str(n) * 40, ref=refs[n]),
                user=owner if n != 3 else dict(login="other", id=42, type="User"))

def unexpected():
    Path.home().joinpath("unexpected-request").touch()
    sys.exit(1)

updates = Path.home() / "updates"
if updates.exists() and "repos/rurusasu/dotfiles/git/commits" in sys.argv:
    commit = json.load(sys.stdin)
    assert commit["parents"] == ["1" * 40] and commit["tree"] == "a" * 40
    assert commit["message"].endswith("Hermes-CI-Run: 101\nHermes-CI-Attempt: 2\nHermes-CI-Job: 201")
    print(json.dumps(dict(sha="b" * 40, parents=[dict(sha="1" * 40)], tree=dict(sha="a" * 40))))
    sys.exit()
if updates.exists() and "graphql" in sys.argv:
    request = json.load(sys.stdin)
    assert "updateRefs" in request["query"]
    update = request["variables"]["input"]
    with updates.open("a") as log:
        print(json.dumps(update), file=log)
    print(json.dumps(dict(data=dict(updateRefs=dict(clientMutationId=update["clientMutationId"])))))
    sys.exit()

if sys.argv[1] != "api" or any(a in sys.argv for a in ("POST", "PATCH", "PUT", "DELETE", "--input")):
    unexpected()
url = urlsplit(next(a for a in sys.argv if a.startswith("repos/")))
path = url.path.removeprefix("repos/rurusasu/dotfiles/")
if path == "pulls":
    result = [pr(n) for n in refs]
elif path == "pulls/1":
    result = pr(1)
elif path == "actions/runs":
    sha = parse_qs(url.query)["head_sha"][0]
    n = int(sha[0])
    run = dict(id=100 + n, run_attempt=2, workflow_id=987654, event="pull_request",
               head_sha=sha, head_repository=repo, head_branch=refs[n], pull_requests=[pr(n)],
               status="in_progress", conclusion=None)
    runs = [run]
    if n == 1:
        runs.append(dict(run, id=501, workflow_id=987655, status="completed",
                         conclusion="startup_failure"))
    result = dict(total_count=len(runs), workflow_runs=runs)
elif path == "actions/runs/501/attempts/2/jobs":
    result = dict(total_count=0, jobs=[])
elif match := re.fullmatch(r"actions/runs/10([123])/attempts/2/jobs", path):
    n = int(match[1])
    job = dict(id=200 + n, run_id=100 + n, run_attempt=2, head_sha=str(n) * 40,
               name="Linux build", status="completed", conclusion="failure")
    jobs = [job, dict(job, id=300 + n, name="macOS build", status="in_progress", conclusion=None)]
    if n == 1:
        jobs.append(dict(job, id=401, name="Windows build", conclusion="timed_out"))
    result = dict(total_count=len(jobs), jobs=jobs)
else:
    unexpected()
print(json.dumps(result))
STUB
  chmod +x "$BATS_TEST_TMPDIR/gh"
  ln -s gh "$BATS_TEST_TMPDIR/git"
}

@test "Hermes reports each failed job once for owner PRs while other jobs are running" {
  run bash "$scripts/ci-pr-candidates.sh"
  [ "$status" -eq 0 ]
  jq -es 'sort_by(.pr, .run, .job) | map([.pr, .head, .run, .attempt, .job]) ==
    [[1, "1" * 40, 101, 2, 201], [1, "1" * 40, 101, 2, 401],
     [1, "1" * 40, 501, 2, 0], [2, "2" * 40, 102, 2, 202]]' <<<"$output"
  run bash "$scripts/ci-pr-candidates.sh"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -e "$HOME/unexpected-request" ]
}

@test "Hermes refuses to publish a patch after the failed workflow was rerun" {
  touch "$scripts/dotfiles-ci-publish.enabled"
  run bash "$scripts/ci-pr-candidates.sh" publish 1 1111111111111111111111111111111111111111 101 1 201 <<'PATCH'
diff --git a/scripts/sh/build.sh b/scripts/sh/build.sh
--- a/scripts/sh/build.sh
+++ b/scripts/sh/build.sh
@@ -1 +1 @@
-mkdir "$out"
+mkdir -p "$out"
PATCH
  [ "$status" -eq 1 ]
  [[ "$output" == *"no longer current"* ]]
  [ ! -e "$HOME/unexpected-request" ]
  [ ! -e "$scripts/ci-pr-audit.jsonl" ]
}

@test "Hermes advances only the failed PR branch from the checked head" {
  touch "$scripts/dotfiles-ci-publish.enabled" "$HOME/updates"
  PYTHONPATH="$scripts" python3 -B - publish 1 1111111111111111111111111111111111111111 101 2 201 <<'PY'
import importlib
from pathlib import Path
import sys
from unittest.mock import patch
publisher = importlib.import_module("ci-pr-publish")
with patch.object(publisher, "fetch"), patch.object(publisher, "git"), \
        patch.object(publisher.tempfile, "mkdtemp", return_value=str(Path.home() / "prepared")):
    sys.argv[1] = "prepare"
    publisher.main()
sys.argv[1] = "publish"
publisher.patched_tree = lambda *args: "a" * 40
publisher.main()
PY
  jq -es 'length == 1 and .[0].repositoryId == "dotfiles" and .[0].refUpdates == [{
    name: "refs/heads/codex/hermes-fix", beforeOid: ("1" * 40), afterOid: ("b" * 40), force: false
  }]' "$HOME/updates"
  jq -es 'length == 2 and (map(.event) == ["prepared", "published"])
    and all(.[]; .pr == 1 and .run == 101 and .attempt == 2 and .job == 201
      and .head == ("1" * 40) and (.at | length > 0))
    and .[1].repair == ("b" * 40)' "$scripts/ci-pr-audit.jsonl"
  [ ! -e "$HOME/unexpected-request" ]
}

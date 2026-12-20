#!/usr/bin/env bash
# Pass only GitHub metadata to the Desktop routine. Writes require separate opt-ins.
set -euo pipefail
export GH_PROMPT_DISABLED=1 GH_HOST=github.com
# The WSL gateway starts without the Home Manager profile on PATH.
PATH="$PATH:/etc/profiles/per-user/$(id -un)/bin"
unset GH_TOKEN GITHUB_TOKEN
repo=rurusasu/dotfiles

prs=$(gh pr list --repo "$repo" --author rurusasu --base main --state open --limit 50 \
  --json number,headRefOid,isCrossRepository,isDraft)
rows=$(jq -r '.[] | select(
  .isCrossRepository == false and .isDraft == false and
  (.number | type == "number") and (.headRefOid | test("^[0-9a-f]{40}$"))
) | [.number, .headRefOid] | @tsv' <<<"$prs")
batch=()
while IFS=$'\t' read -r pr head; do
  [[ -n "$pr" ]] || continue
  runs=$(gh api --method GET "repos/$repo/actions/runs" \
    -f event=pull_request -f "head_sha=$head" -F per_page=100)
  candidates=$(jq -c --argjson pr "$pr" --arg head "$head" '
    [.workflow_runs[] | select(
      .head_sha == $head and .head_repository.id == 1092253666 and
      (.workflow_id == 278219157 or .workflow_id == 278208661 or .workflow_id == 278221091) and
      any(.pull_requests[]?; .number == $pr and
        .base.ref == "main" and .base.repo.id == 1092253666 and .head.repo.id == 1092253666)
    )]
    | group_by(.workflow_id)[]
    | max_by(.id)
    | select(.status == "completed" and
        (.conclusion == "failure" or .conclusion == "timed_out" or
         .conclusion == "action_required" or .conclusion == "startup_failure"))
    | {pr: $pr, head: $head, run: .id, attempt: .run_attempt, conclusion}
  ' <<<"$runs")
  [[ -z "$candidates" ]] || batch+=("$candidates")
done <<<"$rows"
directory=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
if (("${#batch[@]}")); then
  printf '%s\n' "${batch[@]}"
  if [[ -f "$directory/dotfiles-ci-publish.enabled" ]]; then
    printf '%s\n' "${batch[@]}" | python3 "$directory/ci-pr-publish.py"
  fi
fi
if [[ -f "$directory/dotfiles-ci-merge.enabled" ]]; then
  bash "$directory/ci-pr-merge.sh"
  # An empty script result would suppress the scheduled readiness report.
  if [[ -n "$rows" ]]; then
    jq -cn '{review_merge_readiness:true}'
  fi
fi

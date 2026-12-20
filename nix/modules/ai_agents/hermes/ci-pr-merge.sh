#!/usr/bin/env bash
# Use GitHub's existing reviews, required checks, and merge protection.
set -euo pipefail
export GH_PROMPT_DISABLED=1 GH_HOST=github.com
unset GH_TOKEN GITHUB_TOKEN
repo=rurusasu/dotfiles
owner=rurusasu
owner_id=MDQ6VXNlcjM2ODc1NzQ0
fields=number,author,headRefOid,headRefName,baseRefName,state,isCrossRepository,isDraft,reviewDecision,mergeStateStatus

# Check the pinned GitHub account on both the initial list and the final read.
eligible_prs() {
  jq -r --arg id "$owner_id" --arg owner "$owner" '
    (if type == "array" then .[] else . end) | select(
      .author.id == $id and .author.login == $owner and .author.is_bot == false and
      .state == "OPEN" and .baseRefName == "main" and
      .isCrossRepository == false and .isDraft == false and
      .reviewDecision == "APPROVED" and .mergeStateStatus == "CLEAN" and
      (.headRefOid | test("^[0-9a-f]{40}$"))
    ) | [.number, .headRefOid, .headRefName] | @tsv
  '
}

rows=$(gh pr list --repo "$repo" --author "$owner" --base main --state open --limit 50 --json "$fields" | eligible_prs)
while IFS=$'\t' read -r pr head branch; do
  [[ -n "$pr" ]] || continue
  # A replacement PR also has to match the current source PR.
  if [[ "$branch" =~ ^hermes/ci-pr-([1-9][0-9]*)-([0-9a-f]{16})$ ]]; then
    source="${BASH_REMATCH[1]}"
    prefix="${BASH_REMATCH[2]}"
    original=$(gh pr view "$source" --repo "$repo" --json author,state,headRefOid,baseRefName,isCrossRepository)
    parent=$(jq -er --arg id "$owner_id" --arg prefix "$prefix" '
      select(.author.id == $id and .state == "OPEN" and .baseRefName == "main" and .isCrossRepository == false)
      | .headRefOid | select(test("^[0-9a-f]{40}$") and startswith($prefix))
    ' <<<"$original") || continue
    commit=$(gh api "repos/$repo/git/commits/$head")
    jq -e --arg parent "$parent" '.parents | length == 1 and .[0].sha == $parent' <<<"$commit" >/dev/null || continue
  fi
  checks=$(gh pr checks "$pr" --repo "$repo" --required --json name,bucket) || continue
  jq -e '
    (["Chezmoi source", "Complete"] - map(.name) | length == 0) and
    all(.[]; .bucket == "pass" or .bucket == "skipping")
  ' <<<"$checks" >/dev/null || continue
  fresh=$(gh pr view "$pr" --repo "$repo" --json "$fields" | eligible_prs)
  [[ "$fresh" == "$pr"$'\t'"$head"$'\t'"$branch" ]] || continue
  gh pr merge "$pr" --repo "$repo" --merge --match-head-commit "$head"
  gh pr view "$pr" --repo "$repo" --json number,state,mergedAt
  break
done <<<"$rows"

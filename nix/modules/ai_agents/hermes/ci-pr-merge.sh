#!/usr/bin/env bash
# Use GitHub's existing reviews, required checks, and merge protection.
set -euo pipefail
export GH_PROMPT_DISABLED=1
unset GH_TOKEN GITHUB_TOKEN
repo=rurusasu/dotfiles
fields=number,headRefOid,headRefName,baseRefName,state,isCrossRepository,isDraft,reviewDecision,mergeStateStatus
prs=$(gh pr list --repo "$repo" --base main --state open --limit 50 --json "$fields")
rows=$(jq -r '.[] | select(
  .isCrossRepository == false and .isDraft == false and
  .reviewDecision == "APPROVED" and .mergeStateStatus == "CLEAN" and
  (.headRefName | test("^hermes/ci-pr-[1-9][0-9]*-[0-9a-f]{16}$")) and
  (.headRefOid | test("^[0-9a-f]{40}$"))
) | [.number, .headRefOid, .headRefName] | @tsv' <<<"$prs")
while IFS=$'\t' read -r pr head branch; do
  [[ -n "$pr" ]] || continue
  [[ "$branch" =~ ^hermes/ci-pr-([1-9][0-9]*)-([0-9a-f]{16})$ ]] || continue
  source="${BASH_REMATCH[1]}"
  prefix="${BASH_REMATCH[2]}"
  original=$(gh pr view "$source" --repo "$repo" --json state,headRefOid,baseRefName,isCrossRepository)
  parent=$(jq -er --arg prefix "$prefix" '
    select(.state == "OPEN" and .baseRefName == "main" and .isCrossRepository == false)
    | .headRefOid | select(test("^[0-9a-f]{40}$") and startswith($prefix))
  ' <<<"$original") || continue
  commit=$(gh api --hostname github.com "repos/$repo/git/commits/$head")
  jq -e --arg parent "$parent" '.parents | length == 1 and .[0].sha == $parent' <<<"$commit" >/dev/null || continue
  checks=$(gh pr checks "$pr" --repo "$repo" --required --json bucket) || continue
  jq -e 'length > 0 and all(.[]; .bucket == "pass" or .bucket == "skipping")' <<<"$checks" >/dev/null || continue
  fresh=$(gh pr view "$pr" --repo "$repo" --json "$fields")
  jq -e --arg sha "$head" --arg ref "$branch" '
    .headRefOid == $sha and .headRefName == $ref and .state == "OPEN" and
    .baseRefName == "main" and .isCrossRepository == false and .isDraft == false and
    .reviewDecision == "APPROVED" and .mergeStateStatus == "CLEAN"
  ' <<<"$fresh" >/dev/null || continue
  gh pr merge "$pr" --repo "$repo" --auto --merge --match-head-commit "$head"
  gh pr view "$pr" --repo "$repo" --json number,state,mergedAt
  break
done <<<"$rows"

#!/usr/bin/env bash
# Use GitHub's existing reviews, required checks, and merge protection.
set -euo pipefail
export GH_PROMPT_DISABLED=1 GH_HOST=github.com
unset GH_TOKEN GITHUB_TOKEN
repo=rurusasu/dotfiles
owner=rurusasu
owner_id=MDQ6VXNlcjM2ODc1NzQ0
fields=number,author,headRefOid,headRefName,baseRefName,state,isCrossRepository,isDraft,reviewDecision,mergeStateStatus

# GitHub does not let authors approve their own PR. Only the owner's latest
# unedited review can authorize this head (ASVS 8.2.1, 8.2.2).
owner_approval() {
  # shellcheck disable=SC2016 # GitHub binds the GraphQL variables.
  gh api graphql -F number="$1" -f owner="$owner" -f name="${repo#*/}" -f query='
    query($owner: String!, $name: String!, $number: Int!) {
      repository(owner: $owner, name: $name) {
        owner { id }
        pullRequest(number: $number) {
          reviews(author: $owner, last: 1) {
            nodes {
              author { login ... on User { id } }
              authorAssociation state body submittedAt lastEditedAt isMinimized commit { oid }
            }
          }
        }
      }
    }' | jq -r --arg id "$owner_id" --arg owner "$owner" --arg head "$2" '
      select(.errors == null) | .data.repository | select(.owner.id == $id)
      | .pullRequest.reviews.nodes[0]
      | .author.id == $id and .author.login == $owner and .authorAssociation == "OWNER" and
        .state == "COMMENTED" and .submittedAt != null and .isMinimized == false and
        has("lastEditedAt") and .lastEditedAt == null and .body == "/approve" and .commit.oid == $head
    '
}

# Check the pinned GitHub account on both the initial list and the final read.
eligible_prs() {
  jq -r --arg id "$owner_id" --arg owner "$owner" '
    (if type == "array" then .[] else . end) | select(
      .author.id == $id and .author.login == $owner and .author.is_bot == false and
      .state == "OPEN" and .baseRefName == "main" and
      .isCrossRepository == false and .isDraft == false and
      (.reviewDecision == "APPROVED" or .reviewDecision == "") and .mergeStateStatus == "CLEAN" and
      (.headRefOid | test("^[0-9a-f]{40}$"))
    ) | [.number, .headRefOid, .headRefName, .reviewDecision] | @tsv
  ' | while IFS=$'\t' read -r number sha branch decision; do
    if [[ "$decision" == "" ]]; then
      approved=$(owner_approval "$number" "$sha") || return 1
      [[ "$approved" == true ]] || continue
    fi
    printf '%s\t%s\t%s\n' "$number" "$sha" "$branch"
  done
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
  merged=$(gh pr view "$pr" --repo "$repo" --json number,state,mergedAt,headRefOid,mergeCommit)
  printf '%s\n' "$merged"
  record=$(jq -ec --arg head "$head" '
    select(.state == "MERGED" and .headRefOid == $head and .mergedAt != null
      and (.mergeCommit.oid | test("^[0-9a-f]{40}$")))
    | {event:"merged", at:.mergedAt, pr:.number, head:.headRefOid, merge:.mergeCommit.oid}
  ' <<<"$merged") || exit 1
  directory=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
  if ! (
    umask 077
    printf '%s\n' "$record" >>"$directory/ci-pr-audit.jsonl"
  ); then
    echo "CI audit record unavailable; merge is confirmed." >&2
  fi
  break
done <<<"$rows"

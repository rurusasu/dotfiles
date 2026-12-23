#!/usr/bin/env bats

setup() {
  export PATH="$BATS_TEST_TMPDIR:$PATH" MERGES="$BATS_TEST_TMPDIR/merges"
  export HEAD_SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  script="$BATS_TEST_DIRNAME/../../../nix/modules/ai_agents/hermes/ci-pr-merge.sh"
  cat >"$BATS_TEST_TMPDIR/gh" <<'STUB'
#!/usr/bin/env bash
set -eu
pr() {
  jq -nc --argjson number "$1" --arg id "$2" --arg sha "$HEAD_SHA" '{
    number:$number, author:{id:$id,login:"rurusasu",is_bot:false},
    state:"OPEN", baseRefName:"main", headRefName:"feature/work", headRefOid:$sha,
    isCrossRepository:false, isDraft:false, reviewDecision:env.DECISION, mergeStateStatus:"CLEAN"
  }'
}
owner=MDQ6VXNlcjM2ODc1NzQ0
case "$1 $2" in
  "pr list")
    {
      if [[ "$DECISION" == APPROVED ]]; then pr 1 other; pr 2 "$owner"; pr 3 "$owner"; fi
      pr 4 "$owner"
    } | jq -s . ;;
  "api graphql")
    jq -nc --arg owner "$owner" --argjson review "$REVIEW" '{
      data:{repository:{owner:{id:$owner},pullRequest:{reviews:{nodes:[$review]}}}}
    }' ;;
  "pr checks") echo '[{"name":"Complete","bucket":"pass"},{"name":"Chezmoi source","bucket":"pass"}]' ;;
  "pr view")
    case "$3" in
      2) pr 2 other ;;
      3) HEAD_SHA=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb pr 3 "$owner" ;;
      *) pr "$3" "$owner" ;;
    esac ;;
  "pr merge")
    number=$3
    while [[ "$1" != --match-head-commit ]]; do shift; done
    echo "$number $2" >>"$MERGES" ;;
  *) exit 1 ;;
esac
STUB
  chmod +x "$BATS_TEST_TMPDIR/gh"
}

@test "Hermes merges only an unchanged PR by the owner, including ordinary branches" {
  DECISION=APPROVED bash "$script"
  [ "$(cat "$MERGES")" = "4 $HEAD_SHA" ]
}

@test "Only an explicit owner review on the current head can substitute for an empty decision" {
  local review
  review=$(jq -nc --arg sha "$HEAD_SHA" '{
    author:{id:"MDQ6VXNlcjM2ODc1NzQ0",login:"rurusasu"}, authorAssociation:"OWNER",
    state:"COMMENTED", body:"/approve", commit:{oid:$sha},
    submittedAt:"2026-12-23T00:00:00Z", lastEditedAt:null, isMinimized:false
  }')
  export DECISION=""
  for change in '.author.id = "other"' '.commit.oid = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"' \
    '.body = "Looks good"' '.lastEditedAt = .submittedAt'; do
    REVIEW=$(jq -c "$change" <<<"$review") bash "$script"
    [ ! -e "$MERGES" ]
  done
  DECISION=CHANGES_REQUESTED REVIEW="$review" bash "$script"
  [ ! -e "$MERGES" ]
  REVIEW="$review" bash "$script"
  [ "$(cat "$MERGES")" = "4 $HEAD_SHA" ]
}

#!/usr/bin/env bats

@test "Hermes merges only an unchanged PR by the owner, including ordinary branches" {
  export PATH="$BATS_TEST_TMPDIR:$PATH" MERGES="$BATS_TEST_TMPDIR/merges"
  export HEAD_SHA=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
  cat >"$BATS_TEST_TMPDIR/gh" <<'STUB'
#!/usr/bin/env bash
set -eu
pr() {
  jq -nc --argjson number "$1" --arg id "$2" --arg sha "$HEAD_SHA" '{
    number:$number, author:{id:$id,login:"rurusasu",is_bot:false},
    state:"OPEN", baseRefName:"main", headRefName:"feature/work", headRefOid:$sha,
    isCrossRepository:false, isDraft:false, reviewDecision:"APPROVED", mergeStateStatus:"CLEAN"
  }'
}
owner=MDQ6VXNlcjM2ODc1NzQ0
case "$1 $2" in
  "pr list") { pr 1 other; pr 2 "$owner"; pr 3 "$owner"; pr 4 "$owner"; } | jq -s . ;;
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
  bash "$BATS_TEST_DIRNAME/../../../nix/modules/ai_agents/hermes/ci-pr-merge.sh"
  [ "$(cat "$MERGES")" = "4 $HEAD_SHA" ]
}

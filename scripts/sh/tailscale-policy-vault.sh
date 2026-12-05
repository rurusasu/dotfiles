#!/usr/bin/env bash
set +x
set -euo pipefail
umask 077

fail() {
  printf '%s\n' "$1" >&2
  exit 1
}

canonical_policy() {
  jq -cesS 'select(length == 1 and (.[0] | type == "object")) | .[0]'
}

read_policy_note() {
  op item get "$1" --vault "$OP_POLICY_VAULT_ID" --include-archive --format json |
    jq -er '
      select(.category == "SECURE_NOTE")
      | [.fields[] | select(.id == "notesPlain").value]
      | select(length == 1) | .[0] | select(type == "string")
    ' |
    canonical_policy
} 2>/dev/null

atomic_save() {
  local path=$1 temporary
  [[ ! -d "$path" ]] || fail 'The policy destination must be a file.'
  temporary=$(mktemp -- "$path.XXXXXX" 2>/dev/null) || fail 'Could not create the temporary policy file.'
  trap 'rm -f -- "$temporary"' EXIT
  printf '%s\n' "$policy_json" 2>/dev/null >"$temporary" || fail 'Could not write the policy file.'
  mv -f -- "$temporary" "$path" 2>/dev/null || fail 'Could not install the policy file.'
  trap - EXIT
}

back_up_policy() {
  local tag="policy-sha256/$POLICY_SHA256" item_id title note_body template created=false saved_policy
  item_id=$(
    exec 2>/dev/null
    op item list --vault "$OP_POLICY_VAULT_ID" --categories 'Secure Note' \
      --tags "$tag" --include-archive --format json |
      jq -er --arg tag "$tag" '
        select(type == "array")
        | map(select((.tags // []) | index($tag)))
        | if length == 0 then "" else .[0].id | select(type == "string" and length > 0) end
      '
  ) || fail 'Could not check the vault for an existing backup.'

  if [[ -z "$item_id" ]]; then
    title=$(TZ=Asia/Tokyo date '+%Y-%m-%d %H:%M:%S JST')
    note_body=$(jq -S . <<<"$policy_json")
    template=$(
      exec 2>/dev/null
      op item template get 'Secure Note' |
        jq -e --rawfile policy /dev/fd/3 '
          select([.fields[] | select(.id == "notesPlain")] | length == 1)
          | (.fields[] | select(.id == "notesPlain")).value = $policy
        ' 3<<<"$note_body"
    ) || fail 'Could not prepare the policy backup.'
    item_id=$(
      exec 2>/dev/null
      op item create - --vault "$OP_POLICY_VAULT_ID" --title "$title" --tags "$tag" --format json <<<"$template" |
        jq -er '.id | select(type == "string" and length > 0)'
    ) || fail 'Could not create the policy backup.'
    created=true
  fi

  saved_policy=$(read_policy_note "$item_id") || fail 'Could not read back the policy backup.'
  [[ "$saved_policy" == "$policy_json" ]] || fail 'The vault backup differs from the policy.'
  if [[ "$created" == true ]]; then
    printf '%s\n' 'Policy backup created and verified.'
  else
    printf '%s\n' 'Matching policy backup already exists and was verified.'
  fi
}

[[ $# == 2 ]] || fail "Usage: $0 {fetch|backup} PATH"
[[ "${OP_POLICY_VAULT_ID:-}" =~ ^[a-z0-9]{26}$ ]] || fail 'A 1Password vault ID is required.'
[[ -n "${OP_SERVICE_ACCOUNT_TOKEN:-}" ]] || fail 'A 1Password service account token is required.'
[[ "${POLICY_SHA256:-}" =~ ^[a-f0-9]{64}$ ]] || fail 'A lowercase SHA-256 digest is required.'

case "$1" in
fetch)
  [[ "${POLICY_ITEM_ID:-}" =~ ^[a-z0-9]{26}$ ]] || fail 'A 1Password Secure Note ID is required.'
  policy_json=$(read_policy_note "$POLICY_ITEM_ID") || fail 'Could not read a JSON policy from the Secure Note.'
  ;;
backup)
  policy_json=$(canonical_policy 2>/dev/null <"$2") || fail 'Could not read a JSON policy from the file.'
  ;;
*)
  fail "Usage: $0 {fetch|backup} PATH"
  ;;
esac

checksum=$(printf '%s\n' "$policy_json" | shasum -a 256)
[[ "${checksum%% *}" == "$POLICY_SHA256" ]] || fail 'The policy does not match the expected SHA-256 digest.'

if [[ "$1" == fetch ]]; then
  atomic_save "$2"
else
  back_up_policy
fi

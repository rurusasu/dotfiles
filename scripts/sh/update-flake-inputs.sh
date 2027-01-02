#!/usr/bin/env bash
# Resolve immutable releases before replacing flake.lock.
set -euo pipefail
flake_root=$(cd "${1:?A flake root is required}" && pwd -P)
case "${2:-git}" in
git) flake_ref="$flake_root" ;;
path) flake_ref="path:$flake_root" ;;
*)
  printf 'Invalid flake source: %s (expected git or path).\n' "$2" >&2
  exit 1
  ;;
esac
lock_file="$flake_root/flake.lock"
[[ -f $lock_file && ! -L $lock_file ]] || {
  printf 'Missing regular lock file: %s\n' "$lock_file" >&2
  exit 1
}

stage=$(mktemp -d "$flake_root/.locks.XXXXXX")
trap 'rm -rf "$stage"' EXIT
nix_options=(--accept-flake-config --extra-experimental-features 'nix-command flakes')
resolve_input() {
  nix "${nix_options[@]}" eval --impure --raw --file "$flake_root/nix/update-inputs.nix" "$@"
}
rex_feed=$(resolve_input rexFeed)
REX_DMG=$(curl -fsSI --proto '=https' -o /dev/null -w '%{redirect_url}' "$rex_feed")
export REX_DMG
releases=$(resolve_input overrides --refresh)
overrides=()
while IFS=$'\t' read -r name ref; do
  overrides+=(--override-input "$name" "$ref")
done <<<"$releases"
export DOTFILES_FLAKE_LOCK="$stage/updated.lock"
nix "${nix_options[@]}" flake update --flake "$flake_ref" \
  --reference-lock-file "$lock_file" --output-lock-file "$DOTFILES_FLAKE_LOCK" "${overrides[@]}"
# shellcheck source=scripts/sh/lib/flake-lock.sh
. "$flake_root/scripts/sh/lib/flake-lock.sh"
eval_flake_lock "$flake_root" normalized >"$stage/flake.lock"
if ! cmp -s "$lock_file" "$stage/flake.lock"; then
  # A lock updated on Linux can still break the Darwin test runner, and vice versa.
  nix "${nix_options[@]}" eval --no-update-lock-file --reference-lock-file "$stage/flake.lock" \
    --json "$flake_ref#checks" --apply 'builtins.mapAttrs (_: checks: checks.nix-unit.drvPath)' >/dev/null
  chmod 644 "$stage/flake.lock"
  mv "$stage/flake.lock" "$lock_file"
  printf 'Updated flake inputs with immutable release URLs.\n'
fi

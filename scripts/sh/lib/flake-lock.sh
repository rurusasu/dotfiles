#!/usr/bin/env bash
# Git checkouts can recover a newer pin even after a direct flake update.
eval_flake_lock() {
  local root=$1 target=$2 committed=
  shift 2
  if [[ -e $root/.git ]] && command -v git >/dev/null; then
    if ! committed=$(GIT_NO_LAZY_FETCH=1 git -C "$root" show HEAD:flake.lock 2>/dev/null); then
      printf 'Warning: cannot read HEAD:flake.lock. Using the working lock only.\n' >&2
      committed=
    fi
  fi
  DOTFILES_COMMITTED_LOCK="$committed" nix --extra-experimental-features 'nix-command flakes' \
    eval --impure --raw --file "$root/nix/update-inputs.nix" "$target" "$@"
}

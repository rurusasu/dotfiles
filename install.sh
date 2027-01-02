#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=scripts/sh/lib/install-options.sh
. "$ROOT/scripts/sh/lib/install-options.sh"
os="$(uname -s)"
arch="$(uname -m)"

case "$os:$arch" in
Darwin:arm64)
  if ((EUID == 0)); then
    printf 'Run the macOS installer as your login user, without sudo.\n' >&2
    exit 1
  fi
  installer=install-macos.sh
  ;;
Linux:x86_64 | Linux:aarch64 | Linux:arm64)
  if [[ -e /etc/NIXOS ]]; then
    installer=install-nixos.sh
  else
    installer=home-manager
  fi
  ;;
*)
  printf 'Unsupported platform: %s/%s (Windows uses install.cmd).\n' "$os" "$arch" >&2
  exit 1
  ;;
esac

checkout="$HOME/.dotfiles"
if [[ $ROOT -ef $checkout ]]; then
  :
elif [[ -e $checkout || -L $checkout ]]; then
  printf 'Existing checkout conflicts with this repository: %s\n' "$checkout" >&2
  exit 1
else
  ln -s "$ROOT" "$checkout"
fi

load_nix() {
  local profile
  command -v nix >/dev/null 2>&1 && return 0
  for profile in \
    /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh \
    "$HOME/.nix-profile/etc/profile.d/nix.sh"; do
    if [[ -r $profile ]]; then
      # Nix profiles probe optional shell variables and are not nounset-safe.
      set +u
      # shellcheck source=/dev/null
      . "$profile"
      set -u
      command -v nix >/dev/null 2>&1 && return 0
    fi
  done
  return 1
}

if ! load_nix; then
  curl -fsSL https://channels.nixos.org/nix-latest/nix-installer | sh -s -- install --no-confirm
  load_nix || {
    printf 'Nix is unavailable after installation.\n' >&2
    exit 1
  }
fi

if [[ ${1:-} == --update-inputs ]]; then
  if [[ $# != 1 || -n ${DOTFILES_FLAKE_REF:-} || $DOTFILES_ALLOW_BUILDS == false ]]; then
    printf 'Use --update-inputs alone with a local, unfrozen checkout.\n' >&2
    exit 64
  fi
  # Never switch the system in the same invocation that fetches new pins.
  if command -v task >/dev/null; then
    exec task --dir "$ROOT" update
  fi
  exec bash "$ROOT/scripts/sh/update-flake-inputs.sh" "$ROOT"
fi

if [[ -z ${DOTFILES_FLAKE_REF:-} ]]; then
  if [[ -e $ROOT/.git ]] && ! GIT_NO_LAZY_FETCH=1 git -C "$ROOT" diff --quiet HEAD -- flake.lock; then
    printf 'Cannot verify flake.lock against HEAD. Review and commit updated inputs before installing.\n' >&2
    exit 1
  fi
  # shellcheck source=scripts/sh/lib/flake-lock.sh
  . "$ROOT/scripts/sh/lib/flake-lock.sh"
  eval_flake_lock "$ROOT" check --offline
fi

if [[ $installer == home-manager ]]; then
  case "$arch" in
  x86_64) system=x86_64-linux ;;
  aarch64 | arm64) system=aarch64-linux ;;
  esac
  exec nix --accept-flake-config --extra-experimental-features 'nix-command flakes' \
    run ${install_flake_options[@]+"${install_flake_options[@]}"} "$ROOT#home-manager" -- switch \
    --flake "${DOTFILES_FLAKE_REF:-$ROOT#$system}" --impure ${install_flake_options[@]+"${install_flake_options[@]}"} "$@"
fi

exec "$ROOT/scripts/sh/$installer" "$@"

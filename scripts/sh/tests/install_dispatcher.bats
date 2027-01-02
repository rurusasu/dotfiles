#!/usr/bin/env bats

setup() {
  REPO_ROOT="$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)"
  TEST_BIN="$BATS_TEST_TMPDIR/bin"
  DISPATCH_LOG="$BATS_TEST_TMPDIR/dispatch.log"
  TEST_CHECKOUT="$BATS_TEST_TMPDIR/home/.dotfiles"
  TEST_NIX_DAEMON_PROFILE="$BATS_TEST_TMPDIR/nix-daemon.sh"
  TEST_NIX_PROFILE_FIXTURE="$BATS_TEST_TMPDIR/nix-daemon-fixture.sh"
  TEST_NIX_BIN="$BATS_TEST_TMPDIR/nix-bin"
  mkdir -p "$TEST_BIN" "$TEST_NIX_BIN" "${TEST_CHECKOUT%/*}"
  export PATH="$TEST_BIN:$PATH"
  export DISPATCH_LOG TEST_NIX_DAEMON_PROFILE TEST_NIX_PROFILE_FIXTURE TEST_NIX_BIN
  unset DOTFILES_ALLOW_BUILDS DOTFILES_FLAKE_REF NIX_CONFIG
  export TEST_CONFIG_LOG="$BATS_TEST_TMPDIR/nix-config"
  cat >"$TEST_BIN/nix" <<'EOF'
#!/usr/bin/env bash
printf 'nix=%s\n' "$*" >>"$DISPATCH_LOG"
printf '%s' "${NIX_CONFIG:-}" >"$TEST_CONFIG_LOG"
EOF
  chmod +x "$TEST_BIN/nix"
}

write_uname_stub() {
  cat >"$TEST_BIN/uname" <<'EOF'
#!/usr/bin/env bash
case "${1:-}" in
	-s) printf '%s\n' "${TEST_UNAME_S}" ;;
	-m) printf '%s\n' "${TEST_UNAME_M}" ;;
	*) exit 2 ;;
esac
EOF
  chmod +x "$TEST_BIN/uname"
}

write_dispatch_repo() {
  mkdir -p "$BATS_TEST_TMPDIR/repo/scripts/sh/lib"
  cp "$REPO_ROOT/scripts/sh/lib/install-options.sh" "$BATS_TEST_TMPDIR/repo/scripts/sh/lib/"
  cp "$REPO_ROOT/scripts/sh/lib/flake-lock.sh" "$BATS_TEST_TMPDIR/repo/scripts/sh/lib/"
  cp "$REPO_ROOT/flake.lock" "$BATS_TEST_TMPDIR/repo/flake.lock"
  cp "$REPO_ROOT/taskfiles/nix/taskfile.yml" "$BATS_TEST_TMPDIR/repo/Taskfile.yml"
  cat >"$BATS_TEST_TMPDIR/repo/scripts/sh/update-flake-inputs.sh" <<'EOF'
set -eu
printf 'updated\n' >>"$1/updates"
echo >>"$1/flake.lock"
EOF
  sed -e "s|/etc/NIXOS|$BATS_TEST_TMPDIR/NIXOS|g" \
    -e "s|\$HOME/.dotfiles|$TEST_CHECKOUT|g" \
    -e "s|/nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh|$TEST_NIX_DAEMON_PROFILE|g" \
    -e "s|\$HOME/.nix-profile/etc/profile.d/nix.sh|$BATS_TEST_TMPDIR/nix.sh|g" \
    "$REPO_ROOT/install.sh" >"$BATS_TEST_TMPDIR/repo/install.sh"
  chmod +x "$BATS_TEST_TMPDIR/repo/install.sh"
  for installer in install-macos.sh install-nixos.sh; do
    cat >"$BATS_TEST_TMPDIR/repo/scripts/sh/$installer" <<'EOF'
#!/usr/bin/env bash
printf 'target=%s args=%s\n' "${0##*/}" "$*" >"$DISPATCH_LOG"
EOF
    chmod +x "$BATS_TEST_TMPDIR/repo/scripts/sh/$installer"
  done
}

write_nix_profile_fixture() {
  mv "$TEST_BIN/nix" "$TEST_NIX_BIN/nix"
  cat >"$TEST_NIX_PROFILE_FIXTURE" <<'EOF'
# Nix profiles probe optional shell variables without requiring them to be set.
if [ -n "$ZSH_VERSION" ]; then
	:
fi
export PATH="$TEST_NIX_BIN:$PATH"
EOF
}

run_installer_checking_nounset() {
  # Keep the host's real Nix out of this missing-Nix/profile-loading fixture.
  for tool in bash dirname cat cp ln sh; do
    ln -s "$(command -v "$tool")" "$TEST_BIN/$tool"
  done
  run env -u ZSH_VERSION PATH="$TEST_BIN:/usr/bin:/bin" bash -c '
exec() {
	case "$-" in
		*u*) ;;
		*) printf "nounset was not restored before dispatch\n" >&2; return 91 ;;
	esac
	builtin exec "$@"
}
test_installer=$1
shift
source "$test_installer"
' bash "$BATS_TEST_TMPDIR/repo/install.sh" --example
}

@test "Darwin uses the existing lock and dispatches with arguments intact" {
  write_uname_stub
  write_dispatch_repo
  export TEST_UNAME_S=Darwin TEST_UNAME_M=arm64

  run "$BATS_TEST_TMPDIR/repo/install.sh" --example

  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/repo/updates" ]
  grep -q '^target=install-macos.sh args=--example$' "$DISPATCH_LOG"
  [[ $TEST_CHECKOUT -ef "$BATS_TEST_TMPDIR/repo" ]]
}

@test "an explicit update never dispatches the installer or applies uncommitted pins" {
  write_uname_stub
  write_dispatch_repo
  export TEST_UNAME_S=Darwin TEST_UNAME_M=arm64
  local repo="$BATS_TEST_TMPDIR/repo"
  git init -q -b main "$repo"
  git -C "$repo" add flake.lock
  git -C "$repo" -c user.name=Test -c user.email=test@example.invalid commit -qm initial --no-gpg-sign

  run "$repo/install.sh" --update-inputs
  [ "$status" -eq 0 ]
  [ "$(cat "$repo/updates")" = updated ]
  [ ! -e "$DISPATCH_LOG" ]

  run "$repo/install.sh"
  [ "$status" -ne 0 ]
  [ ! -e "$DISPATCH_LOG" ]
}

@test "a rejected local lock stops installation before the platform installer runs" {
  write_uname_stub
  write_dispatch_repo
  export TEST_UNAME_S=Darwin TEST_UNAME_M=arm64
  printf '#!/usr/bin/env bash\nexit 43\n' >"$TEST_BIN/nix"

  run "$BATS_TEST_TMPDIR/repo/install.sh"

  [ "$status" -eq 43 ]
  [ ! -e "$DISPATCH_LOG" ]
}

@test "macOS activates an existing Nix profile when nix is missing from PATH" {
  write_uname_stub
  write_dispatch_repo
  write_nix_profile_fixture
  cp "$TEST_NIX_PROFILE_FIXTURE" "$TEST_NIX_DAEMON_PROFILE"
  export TEST_UNAME_S=Darwin TEST_UNAME_M=arm64
  cat >"$TEST_BIN/curl" <<'EOF'
#!/usr/bin/env bash
printf 'unexpected installer download\n' >&2
exit 92
EOF
  chmod +x "$TEST_BIN/curl"

  run_installer_checking_nounset

  [ "$status" -eq 0 ]
  grep -q '^target=install-macos.sh args=--example$' "$DISPATCH_LOG"
}

@test "missing Nix bootstraps with upstream Nix and activates its profile with nounset restored" {
  write_uname_stub
  write_dispatch_repo
  write_nix_profile_fixture
  export TEST_UNAME_S=Linux TEST_UNAME_M=x86_64
  cat >"$TEST_BIN/curl" <<'EOF'
#!/usr/bin/env bash
[[ "$*" == '-fsSL https://channels.nixos.org/nix-latest/nix-installer' ]] || exit 93
cat <<'INSTALLER'
[ "$*" = 'install --no-confirm' ] || exit 94
cp "$TEST_NIX_PROFILE_FIXTURE" "$TEST_NIX_DAEMON_PROFILE"
INSTALLER
EOF
  chmod +x "$TEST_BIN/curl"

  run_installer_checking_nounset

  [ "$status" -eq 0 ]
  [ -f "$TEST_NIX_DAEMON_PROFILE" ]
  grep -q 'home-manager -- switch' "$DISPATCH_LOG"
}

@test "NixOS dispatches to the native installer" {
  write_uname_stub
  write_dispatch_repo
  marker="$BATS_TEST_TMPDIR/NIXOS"
  touch "$marker"
  export TEST_UNAME_S=Linux TEST_UNAME_M=x86_64

  run "$BATS_TEST_TMPDIR/repo/install.sh" --example

  [ "$status" -eq 0 ]
  grep -q '^target=install-nixos.sh args=--example$' "$DISPATCH_LOG"
}

@test "non-NixOS Linux applies locked Home Manager with arguments intact" {
  write_uname_stub
  write_dispatch_repo
  local dispatch_root
  dispatch_root="$(cd "$BATS_TEST_TMPDIR/repo" && pwd -P)"
  export TEST_UNAME_S=Linux TEST_UNAME_M=x86_64

  run "$BATS_TEST_TMPDIR/repo/install.sh" --example

  [ "$status" -eq 0 ]
  [[ $TEST_CHECKOUT -ef "$BATS_TEST_TMPDIR/repo" ]]
  ! grep -q 'flake update' "$DISPATCH_LOG"
  grep -Fq -- "run --no-update-lock-file $dispatch_root#home-manager -- switch --flake $dispatch_root#x86_64-linux --impure --no-update-lock-file --example" "$DISPATCH_LOG"
}

@test "unsupported platforms are rejected and direct Windows users to install.cmd" {
  write_uname_stub
  for platform in MINGW64_NT:x86_64 Darwin:x86_64; do
    export TEST_UNAME_S="${platform%:*}" TEST_UNAME_M="${platform#*:}"
    run "$REPO_ROOT/install.sh"
    [ "$status" -ne 0 ]
    [[ $output == *"Unsupported platform"* ]]
    [[ $output == *"install.cmd"* ]]
  done
}

@test "frozen standalone Home Manager uses its prepared target without updating inputs or building" {
  write_uname_stub
  write_dispatch_repo
  export TEST_UNAME_S=Linux TEST_UNAME_M=x86_64
  run env DOTFILES_ALLOW_BUILDS=false \
    DOTFILES_FLAKE_REF=path:/nix/store/prepared-source#x86_64-linux \
    "$BATS_TEST_TMPDIR/repo/install.sh"
  [ "$status" -eq 0 ]
  [ ! -e "$BATS_TEST_TMPDIR/repo/updates" ]
  run grep -q 'flake update' "$DISPATCH_LOG"
  [ "$status" -eq 1 ]
  grep -Fq 'run --no-update-lock-file' "$DISPATCH_LOG"
  grep -Fq -- '--flake path:/nix/store/prepared-source#x86_64-linux' "$DISPATCH_LOG"
  grep -Fxq 'max-jobs = 0' "$TEST_CONFIG_LOG"
  grep -Fxq 'builders =' "$TEST_CONFIG_LOG"
  grep -Fxq 'fallback = false' "$TEST_CONFIG_LOG"
  [ "${NIX_CONFIG-unset}" = unset ]
}

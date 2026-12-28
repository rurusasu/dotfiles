#!/usr/bin/env bash
# Nix platform operations; phase ordering belongs to taskfiles/ci/taskfile.yml.
set -euo pipefail
phase=${1:?phase is required}
target=${2:?target is required}
: "${CI_STATE:?absolute CI state directory is required}"
: "${TESTED_SHA:?tested source SHA is required}"
[[ $CI_STATE == /* && $TESTED_SHA =~ ^[0-9a-f]{40}$ ]] || exit 64
case $target in linux | darwin | wsl) ;; *) exit 64 ;; esac
mkdir -p "$CI_STATE"
repository=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)

case $phase in
source | checks | build)
  # Retry individual read/build operations, never the state-changing installer.
  nix() { bash "$repository/scripts/sh/retry-ci-dns.sh" nix "$@"; }
  ;;
esac

source_path() { jq -er .path "$CI_STATE/source.json"; }
bootstrap_python() {
  local python
  python=$(cat "$CI_STATE/artifacts/$target/bootstrap-python-path.txt")
  [[ $python =~ ^/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._?=-]+$ ]] || exit 1
  printf '%s\n' "$python"
}
root_path() {
  # The consumer has only Nix and the producer's public bootstrap Python before
  # importing. Do not depend on a host/image jq to find the frozen tools.
  "$(bootstrap_python)/bin/python3" -B - "$CI_STATE/artifacts/$target/roots.json" "$1" <<'PY'
import json
import sys

with open(sys.argv[1]) as stream:
    root = json.load(stream)[sys.argv[2]]
if not isinstance(root, str):
    raise ValueError("Artifact root must be a store path")
print(root)
PY
}
record_root() {
  local file="$CI_STATE/roots-$1.json"
  [[ -f $file ]] || printf '{}\n' >"$file"
  jq --arg name "$2" --arg path "$3" '. + {($name): $path}' "$file" >"$file.tmp"
  mv "$file.tmp" "$file"
}

reclaim_runner_store() {
  if [[ ${GITHUB_ACTIONS:-false} == true ]]; then
    df -h /nix/store "$CI_STATE"
    nix store gc --quiet
    df -h /nix/store "$CI_STATE"
  fi
}

wait_for_hermes() {
  local curl jq deadline response
  curl="$(root_path curl)/bin/curl"
  jq="$(root_path jq)/bin/jq"
  deadline=$((SECONDS + 300))
  while :; do
    # shellcheck disable=SC2016 # jq variables must not be expanded by Bash.
    if response=$("$curl" --fail --silent --show-error --max-time 2 \
      -H 'Authorization: Bearer dotfiles-ci-health-probe' http://127.0.0.1:18642/health/detailed 2>&1) &&
      printf '%s' "$response" | "$jq" -e '
        .status == "ok" and .readiness.status == "ok" and
        (.readiness.checks | type == "object" and all(.[]; .status == "ok")) and
        (.readiness.checks as $checks | all(
          ["state_db", "session_store", "config", "model", "disk", "gateway", "background_queues"][];
          . as $required | $checks[$required].status == "ok"))
      ' >/dev/null; then break; fi
    if ((SECONDS >= deadline)); then
      printf '%s\n' "$response" >&2
      return 1
    fi
    sleep 1
  done
}

case $phase in
source)
  [[ $(git -C "$repository" rev-parse HEAD) == "$TESTED_SHA" ]]
  git -C "$repository" diff --exit-code --quiet
  git -C "$repository" diff --cached --exit-code --quiet
  cd "$repository"
  # Give Nix a committed-tree snapshot instead of the local Git fetcher, whose
  # resolve and archive passes can disagree on the source hash on Darwin.
  committed_source="$CI_STATE/committed-source"
  mkdir "$committed_source"
  git -C "$repository" archive --format=tar "$TESTED_SHA" | tar -xf - -C "$committed_source"
  nix flake archive --json --no-update-lock-file "path:$committed_source" >"$CI_STATE/source.json"
  frozen=$(source_path)
  # Retain the exact source and every archived input while build-time GC runs.
  inputs=()
  while IFS= read -r input; do inputs+=("$input"); done \
    < <(jq -er '[.. | objects | .path? // empty] | unique[]' "$CI_STATE/source.json")
  nix build --out-link "$CI_STATE/input" "${inputs[@]}"
  # shellcheck disable=SC2016 # This interpolation is Nix syntax.
  CI_SOURCE_ROOT="$frozen" nix eval --impure --json --expr '
    let f = builtins.getFlake (builtins.getEnv "CI_SOURCE_ROOT");
        p = f.inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
    in builtins.mapAttrs (_: pkg: { path = pkg.outPath; drv = pkg.drvPath; })
      { python = p.python3; curl = p.curl; jq = p.jq; zstd = p.zstd.bin; }
  ' >"$CI_STATE/tools.json"
  tools=()
  while IFS= read -r drv; do tools+=("$drv^*"); done < <(jq -er '.[].drv' "$CI_STATE/tools.json")
  nix build --out-link "$CI_STATE/tool" "${tools[@]}"
  jq -er .python.path "$CI_STATE/tools.json" >"$CI_STATE/python-path"
  ;;
checks)
  [[ $target != wsl ]] || exit 64
  source=$(source_path)
  system=$(nix eval --impure --raw --expr builtins.currentSystem)
  # Build the native VM in the Linux build phase, after the ordinary checks.
  nix eval --json "$source#checks.$system" --apply \
    'allChecks: let
      checks = builtins.removeAttrs allChecks [ "treefmt" "nix-unit" ];
      regular = builtins.filter (check: !(check ? driver)) (builtins.attrValues checks);
    in { unit = allChecks.nix-unit.drvPath; derivations = map (check: check.drvPath) regular; }' >"$CI_STATE/checks.json"
  [[ $(jq '.derivations | length' "$CI_STATE/checks.json") -gt 0 ]]
  checks=()
  while IFS= read -r check; do checks+=("$check^*"); done < <(jq -er '.derivations[]' "$CI_STATE/checks.json")
  # Keep the evaluator's peak memory separate from package compilers.
  nix build --out-link "$CI_STATE/unit" --no-update-lock-file --print-build-logs "$(jq -er .unit "$CI_STATE/checks.json")^*"
  nix build --out-link "$CI_STATE/check" --no-update-lock-file --print-build-logs "${checks[@]}"
  ;;
build)
  source=$(source_path)
  if [[ $target == darwin ]]; then
    # shellcheck source=/dev/null
    source "$repository/scripts/sh/lib/darwin-flake.sh"
    write_darwin_flake "$CI_STATE/darwin-flake" "$(id -un)" "$source" true
    nix flake lock --offline "path:$CI_STATE/darwin-flake"
    nix flake archive --json --no-update-lock-file --no-write-lock-file "path:$CI_STATE/darwin-flake" >"$CI_STATE/deployment.json"
    deployment=$(jq -er .path "$CI_STATE/deployment.json")
    nix build --out-link "$CI_STATE/deployment" "$deployment"
    system=$(nix build --out-link "$CI_STATE/system" --no-update-lock-file --print-out-paths --print-build-logs "$deployment#darwinConfigurations.macos.system")
    record_root darwin system "$system"
    record_root darwin deployment "$deployment"
    # Build the same derivation as the public app; a raw program string loses
    # its derivation context and cannot realise an uncached store output.
    # shellcheck disable=SC2016 # The package system interpolation is Nix syntax.
    rebuild=$(CI_SOURCE_ROOT="$source" nix build --impure --out-link "$CI_STATE/rebuild" --no-update-lock-file --print-out-paths --print-build-logs --expr '
      let f = builtins.getFlake (builtins.getEnv "CI_SOURCE_ROOT");
      in f.inputs.nix-darwin.packages.${builtins.currentSystem}.darwin-rebuild
    ')
    record_root darwin rebuild "$rebuild"
  elif [[ $target == wsl ]]; then
    system=$(nix build --impure --out-link "$CI_STATE/system" --no-update-lock-file --print-out-paths --print-build-logs "$source#nixosConfigurations.nixos.config.system.build.toplevel")
    record_root wsl system "$system"
  else
    if [[ ${CI_LINUX_REQUIRED:-false} == true ]]; then
      nix build --no-link --no-update-lock-file --print-build-logs "$source#homeConfigurations.x86_64-linux.activationPackage"
      reclaim_runner_store
      vm="$source#checks.x86_64-linux.native-linux-vm"
      # Hold the exact guest closure and free compiler inputs before creating
      # the image. The driver then reuses that closure.
      nix build --out-link "$CI_STATE/linux-system" --no-update-lock-file --print-build-logs "$vm.productionConfiguration.config.system.build.toplevel"
      reclaim_runner_store
      driver=$(nix build --out-link "$CI_STATE/driver" --no-update-lock-file --print-build-logs --print-out-paths "$vm.driver")
      record_root linux driver "$driver"
    fi
  fi
  ;;
export)
  source=$(source_path)
  python=$(cat "$CI_STATE/python-path")
  targets=()
  if [[ $target != linux || ${CI_LINUX_REQUIRED:-false} == true ]]; then
    targets=("$target")
  fi
  for output in "${targets[@]}"; do
    arguments=(--root "source=$source")
    while IFS=$'\t' read -r name path; do arguments+=(--root "$name=$path"); done \
      < <(jq -r 'to_entries[] | [.key,.value.path] | @tsv' "$CI_STATE/tools.json")
    index=0
    while IFS= read -r input; do
      arguments+=(--root "input-$index=$input")
      index=$((index + 1))
    done < <(jq -r '[.. | objects | .path? // empty] | unique[]' "$CI_STATE/source.json")
    while IFS=$'\t' read -r name path; do arguments+=(--root "$name=$path"); done \
      < <(jq -r 'to_entries[] | [.key,.value] | @tsv' "$CI_STATE/roots-$output.json")
    PATH="$(jq -er .zstd.path "$CI_STATE/tools.json")/bin:$PATH" \
      "$python/bin/python3" -B "$repository/scripts/python/prepare_ci_nix_artifact.py" export \
      --target "$output" --tested-sha "$TESTED_SHA" --source "$source" \
      --output "$CI_STATE/artifacts/$output" "${arguments[@]}"
    printf '%s\n' "$python" >"$CI_STATE/artifacts/$output/bootstrap-python-path.txt"
  done
  ;;
import)
  artifact="$CI_STATE/artifacts/$target"
  python=$(bootstrap_python)
  nix-store --realise --option max-jobs 0 --option builders '' "$python"
  "$python/bin/python3" -B "$repository/scripts/python/prepare_ci_nix_artifact.py" import \
    --target "$target" --tested-sha "$TESTED_SHA" --input "$artifact"
  ;;
apply | run-vm)
  if [[ $target == linux ]]; then
    [[ $phase == run-vm ]] || exit 64
    # The driver exercises installer -> reboot -> assertions in its guest.
    driver=$(root_path driver)
    "$driver/bin/nixos-test-driver" >"$CI_STATE/linux-e2e.log" 2>&1 || {
      cat "$CI_STATE/linux-e2e.log"
      exit 1
    }
  elif [[ $target == darwin ]]; then
    [[ $phase == apply ]] || exit 64
    source=$(root_path source)
    deployment=$(root_path deployment)
    [[ ${GITHUB_ACTIONS:-false} == true ]] || {
      echo 'macOS E2E requires a disposable runner.' >&2
      exit 1
    }
    launchctl print "gui/$(id -u)" >/dev/null
    # Exercise replacement of a pre-existing bundle the login user cannot update.
    sudo /bin/mkdir -p /Applications/1Password.app/Contents/Resources
    sudo /usr/bin/touch /Applications/1Password.app/Contents/Resources/dotfiles-ci-root-owned
    sudo /usr/sbin/chown -R root:wheel /Applications/1Password.app
    sudo /bin/chmod -R go-w /Applications/1Password.app
    mkdir -p "$HOME/.hermes"
    printf '%s\n' 'OPENROUTER_API_KEY=ci' 'API_SERVER_ENABLED=true' 'API_SERVER_KEY=dotfiles-ci-health-probe' 'API_SERVER_PORT=18642' >"$HOME/.hermes/.env"
    chmod 600 "$HOME/.hermes/.env"
    DOTFILES_ALLOW_BUILDS=false \
      DOTFILES_FLAKE_REF="$deployment#macos" "$source/install.sh"
    [[ $(cd /nix/var/nix/profiles/system && pwd -P) == "$(root_path system)" ]]
    # Prove activation auto-starts the service before explicitly restarting it.
    wait_for_hermes
  else
    exit 64
  fi
  ;;
restart)
  [[ $target == darwin ]] || exit 64
  launchctl kickstart -k "gui/$(id -u)/org.nix-community.home.hermes-agent"
  ;;
verify)
  [[ $target == darwin ]] || exit 64
  system=$(root_path system)
  [[ $(cd /nix/var/nix/profiles/system && pwd -P) == "$system" ]]
  [[ $(/usr/bin/stat -f %u /Applications/1Password.app) == 0 ]]
  [[ ! -e /Applications/1Password.app/Contents/Resources/dotfiles-ci-root-owned ]]
  /usr/bin/codesign --verify --deep --strict \
    --test-requirement='=identifier "com.1password.1password" and anchor apple generic and certificate leaf[subject.OU] = "2BUA8C4S2C"' \
    /Applications/1Password.app
  # Check both pinned and unpinned apps without launching them on the runner.
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -dump |
    sed -n 's|^path: *\(.*\.app\) (.*$|\1|p' >"$CI_STATE/registered-apps.txt"
  for app in "$HOME/Applications/Home Manager Apps/"*.app; do
    grep -Fx "$app" "$CI_STATE/registered-apps.txt"
  done
  /bin/zsh -lic 'hermes --version'
  [[ -L "$HOME/Applications/Hermes Agent.app" ]]
  /usr/bin/codesign --verify --deep --strict "$HOME/Applications/Hermes Agent.app"
  launchctl print "gui/$(id -u)/org.nix-community.home.hermes-agent" >"$CI_STATE/hermes-launchd.txt"
  grep -Eq 'state = running|pid = [0-9]+' "$CI_STATE/hermes-launchd.txt"
  wait_for_hermes
  ;;
*) exit 64 ;;
esac

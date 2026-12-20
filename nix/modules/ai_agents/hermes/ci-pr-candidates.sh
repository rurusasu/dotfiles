#!/usr/bin/env bash
# The gateway starts without the Home Manager or system profiles on PATH.
set -euo pipefail
export GH_PROMPT_DISABLED=1 GH_HOST=github.com
PATH="$PATH:/etc/profiles/per-user/$(id -un)/bin:/run/current-system/sw/bin"
unset GH_TOKEN GITHUB_TOKEN
directory=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
python=${HERMES_PYTHON:-python3}

if (($#)); then
  exec "$python" -B "$directory/ci-pr-publish.py" "$@"
fi
"$python" -B "$directory/ci-pr-publish.py" scan
if [[ -f "$directory/dotfiles-ci-merge.enabled" ]]; then
  # Hermes discards successful scan output if the script exits nonzero.
  bash "$directory/ci-pr-merge.sh" || printf '%s\n' '{"merge_check_failed":true}'
fi

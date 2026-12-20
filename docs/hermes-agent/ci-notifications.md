# WSL CI notifications

The receiver module is opt-in and separate from the usual Hermes profile.
It accepts signed CI metadata through Tailscale Serve, never Funnel. Both
the webhook and the native 15-minute catch-up job run the same local receipt
sweep. The SQLite key includes the repository, run ID and attempt. No model
or repository write is used by this profile.

On recovery, the sweep checks earlier attempts when the latest run was
rerun before WSL came back. It records each unseen completed success or
failure within the existing recovery window, rather than only the final
outcome. It stops at a previously recorded attempt or the recovery baseline.
It does not backfill attempts preceding an already recorded result.

## Rollout checks

1. Confirm the Tailscale rules allow only the existing notifier tag to access
   the intended WSL HTTPS port and that no other Serve or Funnel route is active.
2. Provision the matching signing key as a root-readable runtime file (not in
   the Nix store) and GitHub Environment secret. Store the endpoint as an
   Environment secret. Leave the GitHub sender disabled until the receiver is
   healthy, and verify the selected host's normal startup configuration is kept.
3. Enable the Nix option only on the target WSL instance. Check that an accepted
   webhook runs the native cron job, a rejected signature does not, and that a
   result reclaimed from GitHub history is not recorded again by the webhook.
4. Verify a Windows-side launch and lifetime mechanism separately. A Linux
   systemd service alone does not keep WSL alive. Test after the last terminal
   closes, and after a real Windows startup before opening a WSL terminal.
   A task using an interactive logon only provides coverage after sign-in.
5. Enable the sender only after the applicable startup and idle checks pass.
   Roll back by disabling it first, then stopping the Serve and receiver
   services. Retain the receipt database when rolling back.

Use a separate, isolated workspace for any future repair experiment.
This module must not run instructions or commands from CI output, apply an
agent patch, publish a PR, or merge.

## Move from a temporary receiver

If the host already has standalone copies of these two systemd units, do not
start a second receiver or have two owners of the Tailscale Serve route.

1. Evaluate and build the target NixOS configuration with
   `dotfiles.hermesCiNotify.enable = true;` before changing the running host.
   Leave the module off on other hosts. Confirm the root-owned webhook signing
   key stays outside the store, and do not rotate it during this cutover.
2. Pause the GitHub sender and stop the two temporary units. Check that their
   foreground Serve route has gone away. Retain both the signing key and the
   systemd state directory, including the receipt database. Remove only the
   temporary unit links once their source and rollback path have been checked.
3. Activate the declarative receiver through the host's usual NixOS rollout.
   Confirm both unit fragment paths now belong to the NixOS generation and
   that the HTTPS route is tailnet-only. Re-enable the sender after the
   receiver is ready; verify an actual delivery and check for missing receipts.
4. Retain the previous NixOS generation and restore it if the cutover fails.
   If it does not contain the receiver, restore the previous temporary unit
   links before re-enabling the sender. Do not reset the receipt database.

The Windows launch task is separate from these two Linux units. An interactive
logon trigger does not receive notifications while Windows is powered off or
before its owner signs in. Offline recovery uses the CI history sweep instead.

## Optional formatting repair

The sender and receipt sweep cover trusted main-branch pushes for Chezmoi CI and Bootstrap CI.
They also record failed Chezmoi CI, Bootstrap CI and CodeQL results from same-repository
pull requests targeting main. Successful PR runs, forks, unrelated branches and canceled
runs are excluded. No filter is applied to the kind of failed job. Successful PR completions send only a wake-up signal for merge review; they are not persisted as PR failure receipts.
The receiver records only GitHub-verified metadata; it does not check out PR code or
pass logs to the repair worker. The existing format repair still requires a trusted main push.
When `dotfiles.hermesCiNotify.formatRepair.enable` is enabled on WSL, a receipt wakes a
separate non-root service. Its timer catches up after startup or a dropped delivery.
The notification gateway still has no GitHub write credential, and the repair service
does not open the notification database or use the webhook signing key.

The initial repair rule is intentionally narrow: the current main SHA must have a new
Bootstrap Lint failure reporting formatter changes, and exactly one changed, supported Nix
file must produce an idempotent nixfmt result with the same parsed expression. The worker
never evaluates the repo or executes instructions from logs. It creates a normal reviewable
PR on a separate branch, one open repair at a time. It never writes to main or auto-merges.
A failed or ambiguous case is left for manual review.

The worker uses the WSL user's existing GitHub CLI authentication. It does not copy tokens
from Hermes or give authentication to the notification gateway. Stop the repair path and
timer to pause publication; receipt delivery does not need to stop.

## Regular Hermes Desktop routine (opt-in)

The regular profile can diagnose current same-repository PR failures separately from the
notification receiver. Use the existing `dotfiles-ci-merge-review` routine so that its
Webhook bridge and 15-minute catch-up cron wake the same job. Do not add a second agent.
The input script only queries GitHub metadata and excludes stale SHAs, superseded runs,
forks, drafts, successes and cancellations from repair proposals. It scans PRs
by `rurusasu`. Publication and auto-merge each require a separate local marker.

To stage this change on the target WSL machine after review, install
`ci-pr-candidates.sh` from this module as `~/.hermes/scripts/ci-pr-candidates.sh` (0700).
Confirm the script works with the normal user’s existing GitHub CLI login. Update the
existing routine by its ID from this module's directory:

```bash
hermes cron edit <job-id> --script ci-pr-candidates.sh \
  --agent --catch-up on --continuity --prompt "$(cat ci-pr-routine.md)"
```

Keep delivery local and the existing schedule. Verify a naturally completed same-repository
PR wakes it once, and compare the result with a cron catch-up without replaying a write.

The routine proposes patches for ordinary CI errors and flags ambiguous cases. To enable
automatic publication, install `ci-pr-publish.py` and its existing `ci-format-repair.py`
helper next to the routine script, confirm its Python, nixfmt and Lix are available to the
Gateway, and create `dotfiles-ci-publish.enabled` there. This enables normal replacement
PRs only when a single file's repair is independently verified by the formatter and the
parsed Nix expression is unchanged. Other failures remain eligible for diagnosis, but
not unattended publication. The original PR is never updated or closed automatically.
Remove the marker to pause publications.

### Auto-merge PRs by rurusasu

Install `ci-pr-merge.sh` next to `ci-pr-candidates.sh` with mode 0700. Create
`~/.hermes/scripts/dotfiles-ci-merge.enabled` to enable auto-merge. Remove this
marker to stop it. The agent reports readiness and cannot authorize a merge.

The script checks the GitHub login and account ID of the PR author twice.
Any branch in this repository can qualify if `rurusasu` opened the PR against
`main`. Drafts, forks and PRs from other accounts are ineligible. GitHub must
report an approved review and a clean merge state. Both `Chezmoi source` and
`Complete` must be present. Every required check must pass or be skipped.

For a generated replacement PR, the original PR must also belong to `rurusasu`
and remain open at the replacement commit's parent SHA. The script rechecks
the author, branch and head before requesting a protected merge of that SHA.
If GitHub blocks the merge, the next run checks the PR again. The script merges
at most one PR per run and leaves the branch in place.

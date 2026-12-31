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

For a host with temporary units, follow [Move from a temporary receiver](#move-from-a-temporary-receiver)
before switching. Two receivers cannot share the webhook port or Serve route.

1. Confirm the Tailscale rules allow only the existing notifier tag to access
   the intended WSL HTTPS port and that no other Serve or Funnel route is active.
2. Provision the matching signing key as a root-readable runtime file (not in
   the Nix store) and GitHub Environment secret. Store the endpoint as an
   Environment secret. Leave the GitHub sender disabled until the receiver is
   healthy, and verify the selected host's normal startup configuration is kept.
3. On the receiving WSL instance, run `sudo touch /etc/nixos/hermes-ci-notify.enable`.
   Rebuild with `./install.sh` or pass `--impure` to `nixos-rebuild` so Nix can
   see the marker. It enables `dotfiles.hermesCiNotify.enable` by default.
   The marker contains no secrets. Pure evaluations ignore it.
   Check that a signed webhook runs the cron job and a rejected signature does
   not. Confirm that the webhook does not duplicate receipts from GitHub history.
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

Deploy the [sender](../../.github/workflows/ci-hermes-notify.yml) on the default
branch first. It sets `X-GitHub-Delivery` to `sha256:` followed by the SHA-256
digest of the exact signed body. This matches both a gateway that echoes the
header and one that computes the ID from the body.

1. Create the marker on the receiving WSL instance only. Build before switching
   with `nix build --impure --no-update-lock-file .#nixosConfigurations.nixos.config.system.build.toplevel`.
   Keep the current generation for rollback. Leave the signing key in place.
2. Pause the sender with the repository variable `HERMES_CI_NOTIFY_ENABLED=false`.
   Wait for pending deliveries to finish. Stop `hermes-ci-notify-serve.service`
   and `hermes-ci-notify.service`. Check that the foreground route is gone with
   `sudo tailscale serve status --json`. Save the two temporary unit links and
   their `multi-user.target.wants` links outside the systemd search path.
   Keep the state directory and receipt database in place.
3. Run `sudo nixos-rebuild switch --store-path "$(readlink -f result)"`.
   Run `systemctl show -p FragmentPath -p ActiveState hermes-ci-notify{,-serve}.service`.
   Their paths should resolve to the units in the new generation.
   Serve waits for `tailscale wait` on each start. Check the HTTPS route in
   `Foreground` and confirm Funnel is off. Restore the sender's previous
   setting once the receiver is healthy. Verify delivery and receipt history.
4. If the switch fails, keep the sender paused. Remove the marker, switch back
   to the previous generation and restore the saved links. Run
   `sudo systemctl daemon-reload` and start both temporary units.
   Check the receiver before restoring the sender.

The Windows launch task is separate from these two Linux units. An interactive
logon trigger does not receive notifications while Windows is powered off or
before its owner signs in. Offline recovery uses the CI history sweep instead.

## Manage the optional workers on WSL

Each worker requires the receiver. Create only the empty, root-owned markers
for the workers you want on this host, then rebuild with `./install.sh`.
Removing a marker and rebuilding disables that worker. Explicit Nix option
values override the markers.

| Marker in `/etc/nixos/`          | Nix option under `dotfiles.hermesCiNotify` | Effect                                           |
| -------------------------------- | ------------------------------------------ | ------------------------------------------------ |
| `hermes-ci-format-repair.enable` | `formatRepair.enable`                      | Allows the repair worker to open formatting PRs. |
| `hermes-ci-desktop-wake.enable`  | `desktopWake.enable`                       | Queues the existing Desktop routine.             |

When replacing temporary workers, stop the old path units and timer first.
Wait for running jobs to finish. After switching, check that the five units
resolve to the versions in `/run/current-system/etc/systemd/system`. The two
path units and the timer should be active. The two services run on demand.
Remove the old unit files, their startup links, and their dedicated GC roots
only after verification. Keep the repair baseline and both Hermes profiles.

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

Use the existing `dotfiles-ci-merge-review` routine so the receiver's
Webhook bridge and 15-minute catch-up cron wake the same job. Do not add a second agent.
The Desktop path unit watches the receiver's `cron/jobs.json`. The worker uses
the configured Hermes environment to find the routine by name. It skips
disabled, queued, or running jobs and jobs that ran in the last five minutes.
The input script only queries GitHub metadata and excludes stale SHAs, superseded runs,
forks, successful runs and cancellations from repair work. The Desktop schedule
also checks the latest attempt of each PR workflow every minute. It reports a
failed job as soon as it sees it, even if other jobs are still running.

The routine handles all branches and workflows for `rurusasu`'s PRs in this
repository targeting `main`, including drafts. It groups
failures by PR and head SHA. A quiet scan skips the model. Every 15 minutes the
routine retries outstanding failures and reports merge readiness when enabled.

From `nix/modules/ai_agents/hermes`, install the scripts as the Desktop user.
Use the existing GitHub CLI login, Git and the Python bundled with Hermes.
The publisher imports the GitHub API helpers from `ci-format-repair.py`.

```bash
scripts="$HOME/.hermes/scripts"
install -d -m 700 "$scripts"
install -m 700 ci-pr-candidates.sh ci-pr-publish.py ci-format-repair.py ci-pr-merge.sh "$scripts/"
hermes cron edit <job-id> --script ci-pr-candidates.sh --schedule '* * * * *' \
  --agent --catch-up on --deliver local --prompt "$(cat ci-pr-routine.md)"
```

To enable automatic publication, run
`install -m 600 /dev/null "$HOME/.hermes/scripts/dotfiles-ci-publish.enabled"`.
Remove the marker to pause publication. Auto-merge has its own marker.

The agent diagnoses failures and prepares a patch in a disposable checkout.
The publisher applies the patch to a fresh index at the source SHA, checks the
diff and compares the resulting Git tree with GitHub's tree. Repairs can change
multiple files of any type. The publisher creates one child commit of the
failed SHA and rechecks the PR author, branch, head, workflow run, attempt
and failed job. It advances only the original PR branch. GitHub checks the
expected head SHA during the update and rejects a stale or non-fast-forward
write. The helper never creates another branch or PR and never writes to
`main`. Review the new CI results on the same PR before merging. If the fix
cannot be established or published, the routine reports the blocker locally.

The regular profile appends compact, non-secret records to
`~/.hermes/scripts/ci-pr-audit.jsonl` when a repair checkout is prepared, a
repair is confirmed published, or a protected merge is confirmed. Each repair
record identifies the PR, source SHA, workflow run, attempt and job; a published
record also identifies the repair SHA. A merge record includes the PR, reviewed
head and merge commit. The repair commit includes `Hermes-CI-Run`,
`Hermes-CI-Attempt` and `Hermes-CI-Job` trailers so GitHub CI can be correlated
even if local cron output expires. Audit output is not a merge authorization.
Measure repair success from subsequent CI on the exact repair SHA; record human
review and upkeep time separately rather than treating elapsed CI time as time
saved.

### Auto-merge PRs by rurusasu

Install `ci-pr-merge.sh` next to `ci-pr-candidates.sh` with mode 0700. Create
`~/.hermes/scripts/dotfiles-ci-merge.enabled` to enable auto-merge. Remove this
marker to stop it. The agent reports readiness and cannot authorize a merge.

The script checks the GitHub login and account ID of the PR author twice.
Any branch in this repository can qualify if `rurusasu` opened the PR against
`main`. Drafts, forks and PRs from other accounts are ineligible. GitHub must
report a clean merge state. Resolve all review threads. Both `Chezmoi source`
and `Complete` must be present. Every required check must pass or be skipped.

Hermes accepts GitHub's `APPROVED` decision. When GitHub reports no review
decision, the repository owner can authorize Hermes to merge the current commit.

1. Sign in as `rurusasu` and open **Files changed** on the PR.
2. Select **Review changes** and enter only `/approve` in the review summary.
3. Select **Comment** and then **Submit review**.

Hermes checks the owner's account ID and latest review again before merging.
The review must be visible, unedited and tied to the current head SHA. After
a new push, review the new commit and submit `/approve` again. A later owner
review replaces the previous one. A comment on the **Conversation** tab has
no effect. This command cannot satisfy a required GitHub approval or override
a request for changes.

For any remaining replacement PR from the old routine, the original PR must also belong to `rurusasu`
and remain open at the replacement commit's parent SHA. The script rechecks
the author, branch and head before requesting a protected merge of that SHA.
If GitHub blocks the merge, the next run checks the PR again. The script merges
at most one PR per run and leaves the branch in place.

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

The regular profile can diagnose current same-repository PR failures separately from the
notification receiver. Use the existing `dotfiles-ci-merge-review` routine so that its
Webhook bridge and 15-minute catch-up cron wake the same job. Do not add a second agent.
The Desktop path unit watches the receiver's `cron/jobs.json`. The worker uses
the configured Hermes environment to find the routine by name. It skips
disabled, queued, or running jobs and jobs that ran in the last five minutes.
The input script only queries GitHub metadata and excludes stale SHAs, superseded runs,
forks, drafts, successful runs and cancellations. It does not read logs or write to GitHub.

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
Remove the marker to pause publications. Auto-merge has its own opt-in: install `ci-pr-merge.sh` next to the routine script
and create `dotfiles-ci-merge.enabled` there. This authorizes only the generated repair
PRs, not their original PRs or arbitrary open PRs. Any ordinary merge using GitHub's
rules is unchanged. The auto-merge step requires an approved, unchanged repair head,
a still-open original PR at the exact parent commit, and terminal successful required
checks on the repair PR itself. It asks GitHub to merge the exact reviewed SHA with the
standard protected merge method. It does not bypass checks, change repository rules, or
delete branches. Remove the marker to stop automatic merges.

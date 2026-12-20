"""Queue the existing Desktop routine when the isolated CI receiver runs."""

from datetime import datetime, timedelta

from cron.executions import live_executions
from cron.jobs import resolve_job_ref, trigger_job


def main():
    job = resolve_job_ref("dotfiles-ci-merge-review")
    if not job:
        raise SystemExit("Missing Hermes routine: dotfiles-ci-merge-review")

    # The regular scheduler may already have handled the same CI update.
    if not job["enabled"] or job.get("manual_run_at") or job["state"] != "scheduled":
        return
    last = job.get("last_run_at")
    if last and datetime.now().astimezone() - datetime.fromisoformat(last) < timedelta(minutes=5):
        return
    if not live_executions([job["id"]]):
        trigger_job(job["id"])


if __name__ == "__main__":
    main()

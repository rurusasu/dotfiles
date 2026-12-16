{
  port ? 8644,
}:
{
  gateway.multiplex_profiles = false;
  cron.catch_up_missed = true;
  secrets.onepassword.enabled = false;
  platforms.webhook = {
    enabled = true;
    extra = {
      inherit port;
      host = "127.0.0.1";
      routes.ci-notify = {
        events = [ "workflow_run" ];
        signature = "github";
        filters = [
          {
            field = "action";
            equals = "completed";
          }
          {
            field = "repository.full_name";
            equals = "rurusasu/dotfiles";
          }
          {
            field = "workflow_run.conclusion";
            "in" = [
              "success"
              "failure"
              "timed_out"
              "startup_failure"
              "action_required"
            ];
          }
        ];
        cron_job = "ci-receipts";
        prompt = "A monitored CI workflow finished.";
      };
    };
  };
}

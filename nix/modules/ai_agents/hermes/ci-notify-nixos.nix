{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.hermesCiNotify;
  desktop = config.home-manager.users.${config.wsl.defaultUser}.services.hermes-agent;
  hermes = desktop.package;
  localEnable =
    unit: description:
    let
      marker = "/etc/nixos/${unit}.enable";
    in
    lib.mkEnableOption description
    // {
      default = builtins.pathExists marker;
      defaultText = lib.literalExpression "builtins.pathExists ${marker}";
    };
  route = "/webhooks/ci-notify";
  profile = pkgs.writeText "hermes-ci-notify.json" (
    builtins.toJSON (import ./ci-notify-profile.nix { inherit (cfg) port; })
  );
  start = pkgs.writeShellApplication {
    name = "hermes-ci-notify-start";
    runtimeInputs = [
      hermes
      pkgs.coreutils
      pkgs.jq
      pkgs.python3
    ];
    text = ''
      export HOME="$STATE_DIRECTORY" HERMES_HOME="$STATE_DIRECTORY"
      install -d -m 0700 "$HERMES_HOME/scripts"
      ln -sfn ${profile} "$HERMES_HOME/config.yaml"
      install -m 0600 ${./ci-receipts.py} "$HERMES_HOME/scripts/ci-receipts.py"
      jobs="$HERMES_HOME/cron/jobs.json"
      if [ ! -e "$jobs" ] || jq -e '.jobs == []' "$jobs" >/dev/null; then
        hermes cron create '*/15 * * * *' --name ci-receipts \
          --catch-up on --no-agent --deliver local --script ci-receipts.py
      fi
      jq -e '.jobs | length == 1 and .[0].name == "ci-receipts" and
        .[0].script == "ci-receipts.py" and .[0].no_agent == true and
        .[0].deliver == "local" and .[0].enabled == true and
        .[0].schedule_display == "*/15 * * * *"' "$jobs" >/dev/null
      WEBHOOK_SECRET=$(cat "$CREDENTIALS_DIRECTORY/webhook")
      if [ "$(printf '%s' "$WEBHOOK_SECRET" | wc -c)" -lt 32 ]; then
        echo "The dedicated webhook signing key is missing or too short." >&2
        exit 1
      fi
      # A transient GitHub outage must not prevent the signed receiver from starting.
      python3 "$HERMES_HOME/scripts/ci-receipts.py" || echo "CI backlog check deferred to cron." >&2
      export WEBHOOK_SECRET
      exec hermes gateway run
    '';
  };
  repair = pkgs.writeShellApplication {
    name = "hermes-ci-format-repair";
    runtimeInputs = with pkgs; [
      gh
      config.nix.package
      nixfmt
      python3
    ];
    text = ''
      exec python3 ${./ci-format-repair.py}
    '';
  };
  serve = pkgs.writeShellApplication {
    name = "hermes-ci-notify-serve";
    runtimeInputs = [
      config.services.tailscale.package
      pkgs.jq
    ];
    text = ''
      # Never overwrite a user-managed Serve route or enable Funnel.
      tailscale serve status --json | jq -e 'length == 0' >/dev/null
      tailscale funnel status --json | jq -e 'length == 0' >/dev/null
      exec tailscale serve --yes --https=443 --set-path=${route} http://127.0.0.1:${toString cfg.port}${route}
    '';
  };
in
{
  options.dotfiles.hermesCiNotify = {
    enable = localEnable "hermes-ci-notify" "the private, notification-only WSL Hermes CI receiver";
    formatRepair.enable = localEnable "hermes-ci-format-repair" "verified single-file Nix formatting PRs on WSL";
    desktopWake.enable = localEnable "hermes-ci-desktop-wake" "CI wake-ups for the existing Hermes Desktop routine";
    port = lib.mkOption {
      type = lib.types.port;
      default = 8644;
      description = "Loopback-only Hermes webhook port.";
    };
    signingKeyFile = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/hermes-ci-secrets/webhook";
      description = "Root-readable signing key outside the Nix store.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      {
        assertion =
          lib.hasPrefix "/" cfg.signingKeyFile && !(lib.hasPrefix builtins.storeDir cfg.signingKeyFile);
        message = "Hermes CI signingKeyFile must be an absolute runtime path outside the Nix store.";
      }
    ];
    systemd = {
      services = {
        hermes-ci-notify = {
          description = "Isolated Hermes CI webhook and local catch-up cron";
          wantedBy = [ "multi-user.target" ];
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          serviceConfig = {
            ExecStart = lib.getExe start;
            DynamicUser = true;
            StateDirectory = "hermes-ci-notify";
            StateDirectoryMode = "0700";
            LoadCredential = [ "webhook:${cfg.signingKeyFile}" ];
            NoNewPrivileges = true;
            ProtectHome = true;
            Restart = "on-failure";
            RestartSec = "30s";
            UMask = "0077";
          };
        };
        hermes-ci-format-repair = lib.mkIf cfg.formatRepair.enable {
          description = "Open verified formatting-only PRs for trusted CI failures";
          after = [ "network-online.target" ];
          wants = [ "network-online.target" ];
          environment = {
            HERMES_CI_REPAIR_PUBLISH = "1";
            GH_PROMPT_DISABLED = "1";
          };
          serviceConfig = {
            Type = "oneshot";
            ExecStart = lib.getExe repair;
            User = config.wsl.defaultUser;
            StateDirectory = "hermes-ci-format-repair";
            StateDirectoryMode = "0700";
            UMask = "0077";
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ProtectHome = "read-only";
            PrivateTmp = true;
            TimeoutStartSec = "3min";
          };
        };
        hermes-ci-desktop-wake = lib.mkIf cfg.desktopWake.enable {
          description = "Wake the existing Desktop-profile Hermes CI routine";
          environment.HERMES_HOME = desktop.hermesHome;
          serviceConfig = {
            Type = "oneshot";
            User = config.wsl.defaultUser;
            ExecStartPre = "${pkgs.coreutils}/bin/sleep 3";
            ExecStart = "${hermes.hermesVenv}/bin/python3 -B ${./ci-desktop-wake.py}";
            NoNewPrivileges = true;
            ProtectSystem = "strict";
            ReadWritePaths = [ "${desktop.hermesHome}/cron" ];
            PrivateTmp = true;
            TimeoutStartSec = "30s";
            UMask = "0077";
          };
        };
        hermes-ci-notify-serve = {
          description = "Private tailnet route to the isolated Hermes CI webhook";
          wantedBy = [ "multi-user.target" ];
          wants = [
            "hermes-ci-notify.service"
            "tailscaled.service"
          ];
          partOf = [
            "hermes-ci-notify.service"
            "tailscaled.service"
          ];
          after = [
            "hermes-ci-notify.service"
            "tailscaled.service"
          ];
          serviceConfig = {
            # tailscaled can signal readiness before the tailnet is running.
            ExecStartPre = "${lib.getExe config.services.tailscale.package} wait";
            ExecStart = lib.getExe serve;
            Restart = "always";
            RestartSec = "30s";
          };
        };
      };
      paths.hermes-ci-format-repair = lib.mkIf cfg.formatRepair.enable {
        description = "Wake the independent repair worker on a Hermes CI receipt";
        wantedBy = [ "multi-user.target" ];
        pathConfig.PathChanged = "/var/lib/hermes-ci-notify/ci-receipts.sqlite3";
      };
      paths.hermes-ci-desktop-wake = lib.mkIf cfg.desktopWake.enable {
        description = "Wake the regular Hermes routine on CI webhook intake";
        wantedBy = [ "multi-user.target" ];
        pathConfig.PathChanged = "/var/lib/hermes-ci-notify/cron/jobs.json";
      };
      timers.hermes-ci-format-repair = lib.mkIf cfg.formatRepair.enable {
        description = "Catch up missed Hermes CI format repairs";
        wantedBy = [ "timers.target" ];
        timerConfig = {
          OnBootSec = "2min";
          OnCalendar = "*-*-* *:00/15:30";
          Persistent = true;
        };
      };
    };
  };
}

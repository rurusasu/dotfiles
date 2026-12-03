{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.kindle;
  user = lib.escapeShellArg config.system.primaryUser;
  mas = lib.getExe pkgs.mas;
in
{
  options.programs.kindle.enable = lib.mkEnableOption "Amazon Kindle from the Mac App Store";

  config = lib.mkMerge [
    { programs.kindle.enable = true; }
    (lib.mkIf cfg.enable {
      environment.systemPackages = [ pkgs.mas ];
      system.activationScripts.postActivation.text = lib.mkAfter ''
        if [[ ! -v DRY_RUN && ''${#hmDryRunArgs[@]} -eq 0 ]] \
          && [[ "$(/usr/bin/stat -f %Su /dev/console)" == ${user} ]] \
          && [[ ! -d "/Applications/Amazon Kindle.app" && ! -d "/Applications/Kindle.app" ]]; then
          if ! /bin/launchctl asuser "$(/usr/bin/id -u ${user})" ${mas} get 302584613; then
            printf '%s\n' 'Kindle installation needs an active Mac App Store session. Sign in and run darwin-rebuild switch again.' >&2
          fi
        fi
      '';
    })
  ];
}

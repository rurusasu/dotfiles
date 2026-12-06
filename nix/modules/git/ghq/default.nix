{
  config,
  lib,
  platform,
  pkgs,
  ...
}:
let
  dev = ''
    dev() {
      local directory session
      directory="$(ghq list --full-path | fzf)" || return
      cd -- "$directory" || return

      if [ -n "''${TMUX:-}" ]; then
        session="''${directory##*/}"
        tmux rename-session "''${session//./-}"
      fi
    }
  '';
in
{
  options.programs.ghq = {
    enable = lib.mkEnableOption "ghq repository management";
    root = lib.mkOption {
      type = lib.types.str;
      default = if platform == "wsl" then "/mnt/d/ghq" else config.home.homeDirectory + "/ghq";
      description = "Root directory for repositories managed by ghq.";
    };
  };

  config = lib.mkMerge [
    { programs.ghq.enable = true; }
    (lib.mkIf config.programs.ghq.enable {
      home.packages = [ pkgs.ghq ];
      home.sessionVariables.GHQ_ROOT = lib.concatStringsSep ":" (
        lib.unique (
          [ config.programs.ghq.root ]
          ++ lib.optional config.programs.gwq.enable config.programs.gwq.settings.worktree.basedir
        )
      );
      programs = {
        git.settings.ghq.user = lib.mkIf config.programs.git.enable (import ../../../home/settings.nix)
        .username;
        bash.initExtra = lib.mkIf config.programs.fzf.enable dev;
        zsh.initContent = lib.mkIf config.programs.fzf.enable dev;
      };
    })
  ];
}

{
  config,
  lib,
  pkgs,
  ...
}:
let
  format = pkgs.formats.toml { };
  executable = lib.getExe pkgs.gwq;
in
{
  options.programs.gwq.enable = lib.mkEnableOption "gwq worktree management";

  options.programs.gwq.settings = lib.mkOption {
    inherit (format) type;
    default = { };
    description = "Declarative gwq configuration, with host-specific worktree locations.";
  };

  config = lib.mkMerge [
    { programs.gwq.enable = true; }
    (lib.mkIf config.programs.gwq.enable {
      home.packages = [ pkgs.gwq ];
      programs.gwq.settings = {
        worktree = {
          basedir = lib.mkDefault config.programs.ghq.root;
          auto_mkdir = lib.mkDefault true;
        };
        naming.template = lib.mkDefault "{{.Host}}/{{.Owner}}/{{.Repository}}={{.Branch}}";
        cd.launch_shell = lib.mkDefault false;
      };

      xdg.configFile."gwq/config.toml".source =
        format.generate "gwq-config.toml" config.programs.gwq.settings;

      programs = {
        git.settings.alias.gtr = lib.mkIf config.programs.git.enable "!gwq add";
        # Completion also provides the wrapper used by `gwq cd` in the current shell.
        bash.initExtra = lib.mkIf config.programs.bash.enable ''
          source <(${executable} completion bash)
        '';
        zsh.initContent = lib.mkIf config.programs.zsh.enable ''
          source <(${executable} completion zsh)
        '';
      };
    })
  ];
}

{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkMerge [
    { programs.fzf.enable = true; }
    (lib.mkIf config.programs.fzf.enable {
      programs.fzf = {
        # Zsh uses standard Ctrl+T/R and Alt+C bindings.
        enableBashIntegration = false;
        enableZshIntegration = true;
        enableFishIntegration = false;
        enableNushellIntegration = false;
        defaultOptions = [
          "--height=60%"
          "--layout=reverse"
          "--border"
          "--prompt=> "
        ];
        fileWidget.zsh.options = [
          "--preview ${
            lib.escapeShellArg (
              if config.programs.bat.enable then
                "bat --color=always --style=numbers --line-range=:200 -- {}"
              else
                "cat -- {}"
            )
          }"
          "--preview-window=right:40%"
        ];
        changeDirWidget.zsh.options = [
          "--preview ${
            lib.escapeShellArg (
              if config.programs.eza.enable then
                "eza --tree --level=2 --icons=always --color=always -- {}"
              else
                "ls -la -- {}"
            )
          }"
          "--preview-window=right:60%"
        ];
      };
      programs.zsh.initContent =
        lib.mkIf
          (
            config.programs.zsh.enable
            && config.programs.zsh.enableCompletion
            && config.programs.fzf.enableZshIntegration
          )
          (
            lib.mkOrder 920 ''
              # fzf-tab wraps the Tab widget installed by Home Manager's fzf integration.
              zstyle ':completion:*:descriptions' format '[%d]'
              zstyle ':completion:*' menu no
              source ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh
            ''
          );
    })
  ];
}

{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkMerge [
    { programs.bat.enable = true; }
    (lib.mkIf config.programs.bat.enable {
      catppuccin.bat.enable = true;
      programs.bat.config = {
        style = "numbers,changes,header,grid";
        paging = "auto";
      };

      # Keep native cat for options, concatenation, and redirected output.
      home.shellAliases.cat = toString (
        pkgs.writeShellScript "cat-with-bat" ''
          if [[ -t 1 && $# -eq 1 && $1 != -* && -f $1 ]]; then
            exec ${lib.getExe config.programs.bat.package} --style=plain --paging=never -- "$1"
          fi
          exec cat "$@"
        ''
      );

      # Normalize man overstrikes before highlighting; keep bat's pager enabled.
      home.sessionVariables = {
        MANPAGER = "${lib.getExe' pkgs.bash "sh"} -c ${lib.escapeShellArg "${lib.getExe pkgs.unixtools.col} -bx | ${lib.getExe config.programs.bat.package} -l man -p"}";
        MANROFFOPT = "-c";
      };
    })
  ];
}

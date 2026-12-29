{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.mkIf (
    config.programs.nixvim.enable && config.programs.nixvim.lsp.servers.html.enable
  ) [ pkgs.vscode-langservers-extracted ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      lsp.servers.html = {
        enable = true;
        package = null;
        config.cmd = [
          (lib.getExe' pkgs.vscode-langservers-extracted "vscode-html-language-server")
          "--stdio"
        ];
      };
    };
  };
}

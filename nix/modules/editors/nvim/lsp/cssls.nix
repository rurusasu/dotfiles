{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.mkIf (
    config.programs.nixvim.enable && config.programs.nixvim.lsp.servers.cssls.enable
  ) [ pkgs.vscode-langservers-extracted ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      lsp.servers.cssls = {
        enable = true;
        package = null;
        config.cmd = [
          (lib.getExe' pkgs.vscode-langservers-extracted "vscode-css-language-server")
          "--stdio"
        ];
      };
    };
  };
}

{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.mkIf (
    config.programs.nixvim.enable && config.programs.nixvim.lsp.servers.oxfmt.enable
  ) [ pkgs.oxfmt ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      lsp.servers.oxfmt = {
        enable = true;
        package = null;
      };
    };
  };
}

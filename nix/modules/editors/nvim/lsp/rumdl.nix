{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.mkIf (
    config.programs.nixvim.enable && config.programs.nixvim.lsp.servers.rumdl.enable
  ) [ pkgs.rumdl ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      lsp.servers.rumdl = {
        enable = true;
        package = null;
      };
    };
  };
}

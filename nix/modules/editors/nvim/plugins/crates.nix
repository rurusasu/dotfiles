{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.mkIf (
    config.programs.nixvim.enable && config.programs.nixvim.plugins.crates.enable
  ) [ pkgs.curl ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      plugins.crates = {
        enable = true;
        settings.lsp = {
          enabled = true;
          completion = true;
        };
      };
    };
  };
}

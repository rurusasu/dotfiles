{
  config,
  lib,
  pkgs,
  ...
}:
let
  marksman =
    if pkgs.stdenv.hostPlatform.isDarwin then
      pkgs.marksman.override {
        # Avoid bootstrapping MSBuild from source on macOS runners.
        dotnetCorePackages = lib.mapAttrs (
          name: package: pkgs.dotnetCorePackages."${name}-bin" or package
        ) pkgs.dotnetCorePackages;
      }
    else
      pkgs.marksman;
in
{
  home.packages = lib.mkIf (
    config.programs.nixvim.enable && config.programs.nixvim.lsp.servers.marksman.enable
  ) [ marksman ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      lsp.servers.marksman = {
        enable = true;
        package = null;
      };
    };
  };
}

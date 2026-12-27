{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.rex;
in
{
  options.programs.rex = {
    enable = lib.mkEnableOption "Superlogical Rex for macOS";
    package = lib.mkOption {
      type = lib.types.package;
      default = import ./package.nix { inherit inputs pkgs; };
      description = "Superlogical Rex macOS client.";
    };
  };

  config = lib.mkMerge [
    { programs.rex.enable = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin true; }
    (lib.mkIf cfg.enable {
      home.packages = [ cfg.package ];
      xdg.configFile."rex/init.lua".text = import ./keybindings.nix {
        inherit lib;
        herdrKeys = config.programs.herdr.settings.keys or { };
      };
      targets.darwin.defaults."com.superlogical.rex" = {
        "Workspace.cursorShader" = "warp";
        "Workspace.cursorShadersEnabled" = true;
      };
    })
  ];
}

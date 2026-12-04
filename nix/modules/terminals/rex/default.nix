{
  config,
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
      default = import ./package.nix { inherit pkgs; };
      description = "Superlogical Rex macOS client.";
    };
  };

  config = lib.mkMerge [
    { programs.rex.enable = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin true; }
    (lib.mkIf cfg.enable {
      home.packages = [ cfg.package ];
    })
  ];
}

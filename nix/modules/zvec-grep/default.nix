{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.zvec-grep;
in
{
  options.programs.zvec-grep = {
    enable = lib.mkEnableOption "zvec-grep workspace search";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ./package.nix { inherit inputs; };
      description = "The zvec-grep package providing zg.";
    };
  };

  config = lib.mkMerge [
    {
      programs.zvec-grep.enable = lib.meta.availableOn pkgs.stdenv.hostPlatform cfg.package;
    }
    (lib.mkIf cfg.enable {
      home.packages = [ cfg.package ];
    })
  ];
}

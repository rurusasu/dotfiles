{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.programs.pi-roam = {
    enable = lib.mkEnableOption "Pi Roam";
    package = lib.mkOption {
      type = lib.types.package;
      default =
        import (if pkgs.stdenv.hostPlatform.isDarwin then ./package-darwin.nix else ./package-linux.nix)
          {
            inherit pkgs;
          };
      description = "Pi Roam desktop on macOS, or the browser-accessible server on Linux.";
    };
  };

  config = lib.mkMerge [
    { programs.pi-roam.enable = lib.mkDefault true; }
    (lib.mkIf config.programs.pi-roam.enable {
      home.packages = [ config.programs.pi-roam.package ];
    })
  ];
}

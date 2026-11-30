{
  config,
  lib,
  pkgs,
  platform,
  ...
}:
{
  options.programs.signal-desktop = {
    enable = lib.mkEnableOption "Signal Desktop";
    package = lib.mkPackageOption pkgs "signal-desktop" { };
  };

  config = lib.mkMerge [
    {
      programs.signal-desktop.enable = lib.mkIf (
        builtins.elem platform [
          "wsl"
          "darwin"
        ]
        && lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.signal-desktop
      ) (lib.mkDefault true);
    }
    (lib.mkIf config.programs.signal-desktop.enable {
      home.packages = [ config.programs.signal-desktop.package ];
    })
  ];
}

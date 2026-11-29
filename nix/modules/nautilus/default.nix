{
  config,
  lib,
  pkgs,
  platform,
  ...
}:
{
  options.programs.nautilus = {
    enable = lib.mkEnableOption "Nautilus";
    package = lib.mkPackageOption pkgs "nautilus" { };
  };

  config = lib.mkMerge [
    { programs.nautilus.enable = lib.mkIf (platform == "wsl") (lib.mkDefault true); }
    (lib.mkIf config.programs.nautilus.enable {
      home.packages = [ config.programs.nautilus.package ];
    })
  ];
}

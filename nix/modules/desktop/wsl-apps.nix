{
  lib,
  pkgs,
  platform,
  ...
}:
{
  config = lib.mkIf (platform == "wsl") {
    programs.btop.enable = true;
    home.packages = with pkgs; [
      nautilus
      signal-desktop
      spotify
    ];
  };
}

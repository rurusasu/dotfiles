{ lib, platform, ... }:
{
  programs.btop.enable = lib.mkIf (platform == "wsl") (lib.mkDefault true);
}

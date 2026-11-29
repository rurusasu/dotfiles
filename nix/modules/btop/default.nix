{
  lib,
  pkgs,
  platform,
  ...
}:
{
  programs.btop.enable = lib.mkIf (
    builtins.elem platform [
      "wsl"
      "darwin"
    ]
    && lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.btop
  ) (lib.mkDefault true);
}

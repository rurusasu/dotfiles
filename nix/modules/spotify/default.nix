{
  config,
  lib,
  pkgs,
  platform,
  ...
}:
{
  options.programs.spotify = {
    enable = lib.mkEnableOption "Spotify";
    package = lib.mkPackageOption pkgs "spotify" { };
  };

  config = lib.mkMerge [
    { programs.spotify.enable = lib.mkIf (platform == "wsl") (lib.mkDefault true); }
    (lib.mkIf config.programs.spotify.enable {
      home.packages = [ config.programs.spotify.package ];
    })
  ];
}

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
    {
      programs.spotify.enable = lib.mkIf (
        builtins.elem platform [
          "wsl"
          "darwin"
        ]
        && lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.spotify
      ) (lib.mkDefault true);
    }
    (lib.mkIf config.programs.spotify.enable {
      home.packages = [ config.programs.spotify.package ];
    })
  ];
}

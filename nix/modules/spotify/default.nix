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

      # Nixpkgs 1.2.98.301 relies on a rate-limited Wayback snapshot.
      # Keep the snapshot first because Spotify's live URL changes over time.
      programs.spotify.package =
        lib.mkIf
          (pkgs.stdenv.hostPlatform.system == "aarch64-darwin" && pkgs.spotify.version == "1.2.98.301")
          (
            lib.mkDefault (
              pkgs.spotify.overrideAttrs (_: {
                version = "1.3.14.3042";
                src = pkgs.fetchurl {
                  urls = [
                    "https://web.archive.org/web/20261222180225/https://download.scdn.co/SpotifyARM64.dmg"
                    "https://download.scdn.co/SpotifyARM64.dmg"
                  ];
                  hash = "sha256-wQxHrI8XAaA3W2ogIptM2uVkZ9hnR3cau7UyWh0mhPI=";
                };
              })
            )
          );
    }
    (lib.mkIf config.programs.spotify.enable {
      home.packages = [ config.programs.spotify.package ];
    })
  ];
}

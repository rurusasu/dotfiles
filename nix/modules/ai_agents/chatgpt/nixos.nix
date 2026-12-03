{
  config,
  lib,
  pkgs,
  ...
}:
let
  chatgpt = config.home-manager.users.${config.wsl.defaultUser}.programs.chatgpt.package;
  inherit (import ./codex-bundle.nix { inherit lib pkgs; } chatgpt) bundledCodex;
in
{
  users.users.muse.packages = [
    bundledCodex
    pkgs.bubblewrap
  ];
}

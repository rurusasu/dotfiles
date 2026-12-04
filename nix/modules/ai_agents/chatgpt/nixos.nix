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
  options.dotfiles.muse.codex.enable =
    lib.mkEnableOption "the bundled Codex CLI for the WSL Muse user";

  config = {
    dotfiles.muse.codex.enable = lib.mkDefault true;
    users.users.muse.packages = lib.mkIf config.dotfiles.muse.codex.enable [
      bundledCodex
      pkgs.bubblewrap
    ];
  };
}

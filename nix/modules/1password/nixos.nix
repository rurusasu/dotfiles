{ config, lib, ... }:
{
  programs._1password.enable = true;
  programs._1password-gui.enable = lib.any (home: home.dotfiles.onePassword.enable or false) (
    lib.attrValues config.home-manager.users
  );
}

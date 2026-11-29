{ lib }:
let
  inherit (import ../../nix/home/keybindings/bindings.nix { inherit lib; }) bindings;
  commands = {
    terminal = [ "ghostty" ];
    browser = [
      "google-chrome"
      "--new-window"
    ];
    browser-private = [
      "google-chrome"
      "--incognito"
      "--new-window"
    ];
    files = [
      "nautilus"
      "--new-window"
    ];
    activity = [
      "ghostty"
      "-e"
      "btop"
    ];
    music = [ "spotify" ];
    notes = [ "obsidian" ];
    editor = [
      "ghostty"
      "-e"
      "nvim"
    ];
    calendar = [
      "google-chrome"
      "--app=https://app.hey.com/calendar/weeks/"
    ];
    email = [
      "google-chrome"
      "--app=https://app.hey.com/"
    ];
    ai = [
      "google-chrome"
      "--app=https://chatgpt.com/"
    ];
    passwords = [ "1password" ];
    messenger-signal = [ "signal-desktop" ];
    messenger-google = [
      "google-chrome"
      "--app=https://messages.google.com/web/"
    ];
    messenger-whatsapp = [
      "google-chrome"
      "--app=https://web.whatsapp.com/"
    ];
    docker = [
      "ghostty"
      "-e"
      "lazydocker"
    ];
  };
  keys = {
    enter = 13;
    slash = 191;
  }
  // builtins.listToAttrs (
    lib.imap0 (index: name: {
      inherit name;
      value = 65 + index;
    }) (lib.stringToCharacters "abcdefghijklmnopqrstuvwxyz")
  );
  modifierBits = {
    super = 0;
    shift = 1;
    alt = 2;
    ctrl = 4;
  };
in
map (binding: {
  inherit (binding) action;
  virtualKey = keys.${binding.key};
  modifiers = lib.foldl' (sum: modifier: sum + modifierBits.${modifier}) 0 binding.modifiers;
  command = lib.escapeShellArgs commands.${binding.action};
}) (builtins.filter (binding: builtins.hasAttr binding.action commands) bindings)

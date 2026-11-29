{
  code,
  files,
  pkgs,
  ...
}:
let
  expected = pkgs.writeText "wsl-apps.json" (
    builtins.toJSON (code.chezmoi.keybindings.wsl-apps { inherit (pkgs) lib; }) + "\n"
  );
in
{
  wsl-app-hotkeys-export =
    pkgs.runCommand "wsl-app-hotkeys-export-check" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        jq -cS . ${files.chezmoi.keybindings."wsl-apps.json"} | cmp - ${expected}
        touch "$out"
      '';
}

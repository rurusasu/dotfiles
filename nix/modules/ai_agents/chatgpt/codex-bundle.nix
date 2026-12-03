{ lib, pkgs }:
chatgpt:
let
  appResources =
    if pkgs.stdenv.hostPlatform.isDarwin then
      "${chatgpt}/Applications/ChatGPT.app/Contents/Resources"
    else
      "${chatgpt}/lib/chatgpt/resources";
  resources =
    if pkgs.stdenv.hostPlatform.isDarwin then "${appResources}/codex-cli/bin" else appResources;
in
{
  inherit appResources resources;
  bundledCodex = pkgs.runCommand "chatgpt-bundled-codex" { } ''
    mkdir -p "$out/bin"
    ln -s ${lib.escapeShellArg "${resources}/codex"} "$out/bin/codex"
  '';
}

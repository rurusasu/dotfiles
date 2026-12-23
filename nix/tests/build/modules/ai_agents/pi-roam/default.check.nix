{ pkgs, fixtures }:
let
  home = fixtures.mkHome pkgs.stdenv.hostPlatform.system [ ];
  package = home.config.programs.pi-roam.package;
in
{
  pi-roam = pkgs.runCommand "pi-roam-check" { } (
    if pkgs.stdenv.hostPlatform.isDarwin then
      ''
        /usr/bin/codesign --verify --deep --strict "${package}/Applications/Pi Roam.app"
        test -x "${package}/Applications/Pi Roam.app/Contents/MacOS/Pi Roam"
        touch "$out"
      ''
    else
      ''
        export HOME="$TMPDIR/home"
        mkdir -p "$HOME"
        ${package}/bin/pi-roam --help > "$out"
        grep -qF "Usage: pi-roam" "$out"
        ${package.runtime}/bin/esbuild --version
        ${package.runtime}/bin/node --input-type=module -e '
          import { piEnvDaemons } from "${package}/libexec/pi-roam/node_modules/@earendil-works/pi-roam/dist/src/daemons.js";
          import { execFileSync } from "node:child_process";
          const daemon = piEnvDaemons().local;
          if (!daemon) throw new Error("Pi Roam cannot find its local machine agent");
          execFileSync(daemon, ["--version"], { stdio: "inherit" });
        '
      ''
  );
}

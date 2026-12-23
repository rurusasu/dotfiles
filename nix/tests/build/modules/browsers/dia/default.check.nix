{
  pkgs,
  inputs,
  fixtures,
  code,
}:
let
  package =
    (code.nix.modules.browsers.dia.package {
      inherit inputs;
      pkgs = fixtures.mkPkgs pkgs.stdenv.hostPlatform.system;
    }).overrideAttrs
      (previous: {
        # Unpacking the macOS bundle also runs on Linux; never execute its binaries there.
        meta = previous.meta // {
          platforms = pkgs.lib.platforms.unix;
        };
      });
in
{
  dia-package = pkgs.runCommand "dia-package-check" { } ''
    app=${package}/Applications/Dia.app
    test -x "$app/Contents/MacOS/Dia"
    test -s "$app/Contents/Info.plist"
    test -L "$app/Contents/Frameworks/Sparkle.framework/Versions/Current"
    test -e "$app/Contents/Frameworks/Sparkle.framework/Versions/Current/Sparkle"
    touch "$out"
  '';
}

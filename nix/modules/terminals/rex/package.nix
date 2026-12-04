{ pkgs }:
let
  version = "1.0.0";
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "superlogical-rex";
  inherit version;

  src = pkgs.fetchurl {
    url = "https://dl.superlogical.com/public/rex-app/stable/Rex-${version}-2275.dmg";
    hash = "sha256-bDkZ7sG1zKglqY/LvMSTadlmOuCRzz7IHbShTUCkbb0=";
  };

  nativeBuildInputs = [ pkgs.undmg ];
  dontFixup = true;

  unpackPhase = ''
    undmg "$src"
  '';
  installPhase = ''
    mkdir -p "$out/Applications"
    cp -R Rex.app "$out/Applications/"
  '';

  meta = {
    description = "Superlogical Rex terminal and multiplexer";
    homepage = "https://www.superlogical.com/rex";
    license = pkgs.lib.licenses.unfree;
    platforms = pkgs.lib.platforms.darwin;
  };
}

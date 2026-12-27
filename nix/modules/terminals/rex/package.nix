{ inputs, pkgs }:
pkgs.stdenvNoCC.mkDerivation {
  name = "superlogical-rex";
  src = inputs.rex;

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

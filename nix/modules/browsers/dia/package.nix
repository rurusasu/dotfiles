{ inputs, pkgs }:
pkgs.stdenvNoCC.mkDerivation {
  name = "dia-browser";
  src = inputs.dia;

  nativeBuildInputs = [ pkgs._7zz ];
  dontFixup = true;

  unpackPhase = ''
    7zz x -bso0 -bsp0 -sns- -snld20 "$src" -ir'!Dia.app'
  '';
  installPhase = ''
    mkdir -p "$out/Applications"
    cp -R Dia/Dia.app "$out/Applications/"
  '';

  meta = {
    description = "The Dia web browser";
    homepage = "https://www.diabrowser.com/";
    license = pkgs.lib.licenses.unfree;
    mainProgram = "Dia";
    platforms = [ "aarch64-darwin" ];
  };
}

{ inputs, pkgs }:
pkgs.stdenvNoCC.mkDerivation {
  name = "dia-browser";
  src = inputs.dia;

  nativeBuildInputs = [ pkgs._7zz ];
  dontFixup = true;

  # Dia ships a disk image that the HFS-only undmg cannot unpack.
  unpackPhase = ''
    7zz x -bso0 -bsp0 -sns- -snld20 "$src" -ir'!Dia.app'
    # Some images include the volume name as a top-level directory.
    if [ ! -d Dia.app ]; then
      mv -- */Dia.app .
    fi
    test -d Dia.app/Contents
  '';
  installPhase = ''
    mkdir -p "$out/Applications"
    cp -R Dia.app "$out/Applications/"
  '';

  meta = {
    description = "The Dia web browser";
    homepage = "https://www.diabrowser.com/";
    license = pkgs.lib.licenses.unfree;
    mainProgram = "Dia";
    platforms = [ "aarch64-darwin" ];
  };
}

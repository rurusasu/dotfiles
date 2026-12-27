{ inputs, pkgs }:
pkgs.stdenvNoCC.mkDerivation {
  name = "pi-roam";
  src = inputs.pi-roam-darwin;
  nativeBuildInputs = [ pkgs.undmg ];
  dontFixup = true;
  unpackPhase = ''
    undmg "$src"
  '';
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/Applications"
    cp -R "Pi Roam.app" "$out/Applications/"
    runHook postInstall
  '';
  meta = {
    description = "Official Pi Roam desktop application";
    homepage = "https://pi.dev/roam";
    license = pkgs.lib.licenses.unfree;
    platforms = [ "aarch64-darwin" ];
    sourceProvenance = [ pkgs.lib.sourceTypes.binaryNativeCode ];
  };
}

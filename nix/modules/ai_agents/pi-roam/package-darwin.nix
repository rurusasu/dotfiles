{ pkgs }:
let
  release = builtins.fromJSON (builtins.readFile ./release.json);
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "pi-roam";
  version = release.build;
  src = pkgs.fetchurl {
    url = "https://dl.earendil.com/pi-roam-mac/stable/files/Pi-Roam-${release.build}.dmg";
    sha256 = "0a319881e03134740034c5c11c29ec1cf753dfe3211936a5fa3044a2031c2bdc";
  };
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

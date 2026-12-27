{
  inputs,
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:
let
  inherit (stdenv.hostPlatform) isLinux system;
  sources = {
    x86_64-linux = inputs.zvec-grep-linux-x64;
    aarch64-linux = inputs.zvec-grep-linux-arm64;
    aarch64-darwin = inputs.zvec-grep-darwin-arm64;
  };
  release = builtins.fromJSON (builtins.readFile sources.${system});
in
stdenv.mkDerivation {
  pname = "zvec-grep";
  inherit (release) version;

  src = fetchurl {
    url = release.dist.tarball;
    hash = release.dist.integrity;
  };

  nativeBuildInputs = lib.optional isLinux autoPatchelfHook;
  buildInputs = lib.optional isLinux stdenv.cc.cc.lib;
  dontBuild = true;
  dontStrip = true;
  dontFixup = !isLinux;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out"
    cp -a . "$out/"
    runHook postInstall
  '';

  meta = {
    description = "Local text and semantic workspace search";
    homepage = "https://github.com/zvec-ai/zvec-grep";
    license = lib.licenses.asl20;
    mainProgram = "zg";
    platforms = builtins.attrNames sources;
  };
}

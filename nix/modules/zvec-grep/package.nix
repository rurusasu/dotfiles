{
  lib,
  stdenv,
  fetchurl,
  autoPatchelfHook,
}:
let
  inherit (stdenv.hostPlatform) isLinux system;
  sources = {
    x86_64-linux = {
      platform = "linux-x64-gnu";
      hash = "sha256-bNqxaSvSDh5Qd5f9ermCRNZ/DsofshVi7m5+zWJFVmU=";
    };
    aarch64-linux = {
      platform = "linux-arm64-gnu";
      hash = "sha256-zngeqsOPSjP21i0UMtG2pjsdUQt2kxgc1YrKLtuyhHM=";
    };
    aarch64-darwin = {
      platform = "darwin-arm64";
      hash = "sha256-/p2bvUcySwz2AcVOJXUpKOfXOvhHtxloq2BTcTLYpHw=";
    };
  };
  source = sources.${system};
in
stdenv.mkDerivation (finalAttrs: {
  pname = "zvec-grep";
  version = "0.3.1";

  src = fetchurl {
    url = "https://registry.npmjs.org/@zvec/zvec-grep-${source.platform}/-/zvec-grep-${source.platform}-${finalAttrs.version}.tgz";
    inherit (source) hash;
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
})

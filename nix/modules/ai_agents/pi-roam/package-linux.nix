{ pkgs }:
let
  inherit (pkgs) lib;
  release = builtins.fromJSON (builtins.readFile ./release.json);
  system =
    {
      x86_64-linux = "linux-x64";
      aarch64-linux = "linux-arm64";
    }
    .${pkgs.stdenv.hostPlatform.system};
  # ASVS 15.2.4 / 11.4.3: use the official dependency bundle and its pinned SHA-256 hashes.
  fetchPiece =
    piece:
    pkgs.fetchurl {
      url = "https://dl.earendil.com/pi-roam/stable/files/${piece.file}";
      inherit (piece) sha256;
    };
  runtime = pkgs.stdenvNoCC.mkDerivation {
    pname = "pi-roam-node";
    version = lib.removePrefix "v" release.node;
    src = fetchPiece release.pieces.node.${system};
    sourceRoot = ".";
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib ];
    dontConfigure = true;
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      mkdir -p "$out"
      cp -R bin lib LICENSE* "$out/"
      runHook postInstall
    '';
  };
  # Keep every upstream daemon so SSH hosts with another OS/CPU still work.
  daemons = pkgs.runCommand "pi-roam-daemons-${release.piEnv}" { } ''
    mkdir -p "$out"
    ${lib.concatMapStringsSep "\n" (piece: ''
      tar -xzf ${fetchPiece piece} -C "$out"
    '') (builtins.attrValues release.pieces.piEnv)}
  '';
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "pi-roam";
  version = release.build;
  src = fetchPiece release.pieces.pi-roam;
  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    mkdir -p "$out/libexec/pi-roam" "$out/bin"
    cp -R bin node_modules "$out/libexec/pi-roam/"
    ln -s ${runtime} "$out/libexec/pi-roam/node"
    ln -s ${daemons} "$out/libexec/pi-roam/pi-env"
    patchShebangs "$out/libexec/pi-roam/bin"
    ln -s "$out/libexec/pi-roam/bin/pi-roam" "$out/bin/pi-roam"
    runHook postInstall
  '';
  passthru = { inherit runtime daemons; };
  meta = {
    description = "Pi Roam server with its bundled Node.js and machine agents";
    homepage = "https://pi.dev/roam";
    license = lib.licenses.unfree;
    mainProgram = "pi-roam";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}

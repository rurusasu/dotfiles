{ inputs, pkgs }:
let
  inherit (pkgs) lib;
  agents = lib.filterAttrs (name: _: lib.hasPrefix "pi-roam-env-" name) inputs;
  runtime = pkgs.stdenvNoCC.mkDerivation {
    name = "pi-roam-node";
    src =
      {
        x86_64-linux = inputs.pi-roam-node-linux-x64;
        aarch64-linux = inputs.pi-roam-node-linux-arm64;
      }
      .${pkgs.stdenv.hostPlatform.system};
    unpackPhase = "tar -xzf $src";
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
  daemons = pkgs.runCommand "pi-roam-daemons" { } ''
    mkdir -p "$out"
    for archive in ${lib.concatStringsSep " " (builtins.attrValues agents)}; do
      tar -xzf "$archive" -C "$out"
    done
  '';
in
pkgs.stdenvNoCC.mkDerivation {
  name = "pi-roam";
  src = inputs.pi-roam-server;
  unpackPhase = "tar -xzf $src";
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

{ inputs, pkgs }:
let
  appName = "Hermes Agent.app";
  release = builtins.fromJSON (builtins.readFile inputs.hermes-desktop);
  asset =
    pkgs.lib.findSingle
      (
        file: pkgs.lib.hasSuffix "-mac-arm64.dmg" file.path && pkgs.lib.hasPrefix "HermesBundled-" file.path
      )
      (throw "Hermes release is missing the Apple Silicon DMG")
      (throw "Hermes release has multiple Apple Silicon DMGs")
      release.files;
in
pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "hermes-agent-bundled";
  version = pkgs.lib.removePrefix "v" release.tag;

  src = pkgs.fetchurl {
    inherit (asset) url sha256;
  };

  outputs = [
    "out"
    "venv"
  ];
  nativeBuildInputs = [
    pkgs._7zz
    pkgs.jq
    pkgs.makeWrapper
  ];
  dontUnpack = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/libexec" "$venv/bin"
    7zz x -bso0 -bsp0 -sns- -snld20 "$src" -ir'!${appName}'
    mv '${appName}' "$out/libexec/"
    app="$out/libexec/${appName}"
    /usr/bin/codesign --verify --deep --strict \
      --test-requirement='=identifier "com.nousresearch.hermes-bundled" and anchor apple generic and certificate leaf[subject.OU] = "763K57MW7Z"' \
      "$app"

    payload="$app/Contents/Resources/agent-payload"
    manifest="$payload/manifest.json"
    tools=$(jq -er '.runtime.toolsDir' "$manifest")
    python=$(jq -er '.runtime.storePython' "$manifest")
    repo=$(jq -er '.runtime.repoDir' "$manifest")
    sitePackages=$(jq -er '.runtime.sitePackages' "$manifest")
    for command in hermes hermes-agent hermes-acp; do
      launcher=$(jq -er --arg command "$command" '.runtime.commands[$command]' "$manifest")
      makeWrapper "$payload/$launcher" "$out/bin/$command" --set HERMES_RUNTIME_DIR "$payload/$tools"
    done
    makeWrapper /usr/bin/open "$out/bin/hermes-desktop" --add-flag -a --add-flag "$app" --add-flag --args
    makeWrapper "$payload/$python" "$venv/bin/python3" \
      --unset PYTHONHOME --set PYTHONPATH "$payload/$repo:$payload/$sitePackages" \
      --set PYTHONDONTWRITEBYTECODE 1
    runHook postInstall
  '';

  passthru = {
    hermesApp = "${finalAttrs.finalPackage}/libexec/${appName}";
    hermesVenv = finalAttrs.finalPackage.venv;
  };
  meta = {
    description = "Official macOS Hermes Desktop and its bundled Agent";
    homepage = "https://hermesagent.com/desktop";
    license = pkgs.lib.licenses.mit;
    mainProgram = "hermes";
    platforms = [ "aarch64-darwin" ];
  };
})

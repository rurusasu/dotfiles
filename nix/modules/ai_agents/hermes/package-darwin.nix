{ pkgs }:
let
  appName = "Hermes Agent.app";
in
pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "hermes-agent-bundled";
  version = "1.0.8";

  src = pkgs.fetchurl {
    url = "https://hermes-assets.nousresearch.com/releases/tag/rc.1-v${finalAttrs.version}/HermesBundled-${finalAttrs.version}-mac-arm64.dmg";
    hash = "sha256-vrLzjyYW90nLwApGoFbKIHFGqapIYHF1+lzWvlyiL40=";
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

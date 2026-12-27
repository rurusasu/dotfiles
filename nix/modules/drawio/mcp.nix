{
  buildNpmPackage,
  importNpmLock,
  lib,
  src,
}:
let
  npmRoot = src + "/mcp-tool-server";
in
buildNpmPackage {
  pname = "drawio-mcp";
  inherit (lib.importJSON (npmRoot + "/package.json")) version;
  inherit src;
  sourceRoot = "source/mcp-tool-server";
  npmDeps = importNpmLock { inherit npmRoot; };
  npmConfigHook = importNpmLock.npmConfigHook;
  # Prepare the shared files without priming the optional CDN cache at install time.
  npmBuildScript = "prepack";
  npmFlags = [ "--ignore-scripts" ];
  meta.mainProgram = "drawio-mcp";
}

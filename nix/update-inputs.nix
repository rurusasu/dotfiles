# Only task update resolves moving release feeds. Builds use flake.lock.
let
  inherit (import ../flake.nix) inputs;
  fetch =
    url:
    (builtins.fetchTree {
      type = "file";
      inherit url;
    }).outPath;
  json = url: builtins.fromJSON (builtins.readFile (fetch url));
  firstMatch =
    pattern: text:
    builtins.head (builtins.head (builtins.filter builtins.isList (builtins.split pattern text)));

  dia = firstMatch ''<enclosure[^>]*[[:space:]]url="https://releases[.]diabrowser[.]com/release/Dia-([0-9.]+-[0-9]+)[.]zip"'' (
    builtins.readFile (fetch "https://releases.diabrowser.com/BoostBrowser-updates.xml")
  );
  hermes = json inputs.hermes-desktop.url;
  pi = json inputs.pi-roam-server.url;
  # The vendor replaces the manifest in place. Lock its immutable archives individually.
  piPieces = {
    pi-roam-server = pi.pieces.pi-roam;
    pi-roam-node-linux-arm64 = pi.pieces.node.linux-arm64;
    pi-roam-node-linux-x64 = pi.pieces.node.linux-x64;
  }
  // builtins.listToAttrs (
    builtins.concatMap (
      name:
      let
        system = builtins.match "pi-roam-env-(.+)" name;
      in
      if system == null then
        [ ]
      else
        [
          {
            inherit name;
            value = pi.pieces.piEnv.${builtins.head system};
          }
        ]
    ) (builtins.attrNames inputs)
  );
  piUrl =
    name: piece:
    assert inputs ? ${name};
    assert builtins.match "[a-zA-Z0-9._-]+[.]tar[.]gz" piece.file != null;
    "https://dl.earendil.com/pi-roam/stable/files/${piece.file}";
  rex = builtins.getEnv "REX_DMG";
  zvec = (json "https://registry.npmjs.org/@zvec/zvec-grep/latest").version;
  zvecUrl = input: builtins.replaceStrings [ "/latest" ] [ "/${zvec}" ] input.url;

  files = builtins.mapAttrs piUrl piPieces // {
    dia = "https://releases.diabrowser.com/release/Dia-${dia}.dmg";
    rex =
      assert
        builtins.match "https://dl[.]superlogical[.]com/public/rex-app/stable/Rex-[0-9.]+-[0-9]+[.]dmg" rex
        != null;
      rex;
    hermes-desktop =
      assert builtins.match "[a-zA-Z0-9.-]+" hermes.archive != null;
      "https://hermes-assets.nousresearch.com/releases/tag/${hermes.archive}/release-candidates.json";
    pi-roam-darwin =
      assert builtins.match "[0-9]+" pi.build != null;
      "https://dl.earendil.com/pi-roam-mac/stable/files/Pi-Roam-${pi.build}.dmg";
    zvec-grep-linux-x64 = zvecUrl inputs.zvec-grep-linux-x64;
    zvec-grep-linux-arm64 = zvecUrl inputs.zvec-grep-linux-arm64;
    zvec-grep-darwin-arm64 = zvecUrl inputs.zvec-grep-darwin-arm64;
  };

  lock = builtins.fromJSON (builtins.readFile (builtins.getEnv "DOTFILES_FLAKE_LOCK"));
  previous = builtins.fromJSON (builtins.readFile ../flake.lock);
  prior = previous.nodes.${previous.nodes.${previous.root}.inputs.nixpkgs};
  # Keep the declared rolling URLs as original, and immutable URLs as locked.
  normalize =
    name: node:
    # A lock may already include an upstream fix ahead of the rolling channel.
    if
      name == "nixpkgs"
      && node.original == prior.original
      && node.locked.lastModified < prior.locked.lastModified
    then
      builtins.trace "Keeping the newer locked nixpkgs revision until the channel catches up" prior
    else if files ? ${name} then
      assert node.locked.url == files.${name};
      assert
        !(piPieces ? ${name})
        || builtins.hashFile "sha256" (builtins.fetchTree node.locked).outPath == piPieces.${name}.sha256;
      node // { original = { inherit (inputs.${name}) type url; }; }
    else if name == "strata-release" then
      let
        manifest = builtins.readFile (builtins.fetchTree node.locked).outPath;
        version = firstMatch "[0-9a-f]{64}  Strata-([0-9]+([.][0-9]+)+)-linux-x86_64[.]AppImage\n" manifest;
        locked = node.locked // {
          url = "https://github.com/Niko1221/Strata/releases/download/v${version}/SHA256SUMS.txt";
        };
      in
      builtins.seq (builtins.fetchTree locked).outPath (node // { inherit locked; })
    else
      node;

  resolved = builtins.listToAttrs (
    map
      (
        input:
        let
          name = lock.nodes.${lock.root}.inputs.${input};
        in
        {
          inherit name;
          value = normalize input lock.nodes.${name};
        }
      )
      (
        builtins.attrNames files
        ++ [
          "nixpkgs"
          "strata-release"
        ]
      )
  );

  # Keep Nix's multi-line lock format without requiring jq at bootstrap.
  render =
    indent: value:
    if builtins.isAttrs value then
      if value == { } then
        "{}"
      else
        "{\n"
        + builtins.concatStringsSep ",\n" (
          map (name: indent + "  " + builtins.toJSON name + ": " + render (indent + "  ") value.${name}) (
            builtins.attrNames value
          )
        )
        + "\n"
        + indent
        + "}"
    else if builtins.isList value then
      if value == [ ] then
        "[]"
      else
        "[\n"
        + builtins.concatStringsSep ",\n" (map (entry: indent + "  " + render (indent + "  ") entry) value)
        + "\n"
        + indent
        + "]"
    else
      builtins.toJSON value;
in
{
  rexFeed = inputs.rex.url;
  overrides =
    assert builtins.match "v[0-9]+[.][0-9]+[.][0-9]+" hermes.tag != null;
    assert (json files.hermes-desktop).files == hermes.files;
    builtins.concatStringsSep "\n" (
      [ "hermes-agent\t${inputs.hermes-agent.url}/${hermes.tag}" ]
      ++ map (name: "${name}\tfile+${files.${name}}") (builtins.attrNames files)
    );
  normalized = render "" (lock // { nodes = lock.nodes // resolved; }) + "\n";
}

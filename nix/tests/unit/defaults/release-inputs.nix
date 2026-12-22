{ files }:
let
  lock = builtins.fromJSON (builtins.readFile files."flake.lock");
  lockedUrl = name: lock.nodes.${lock.nodes.${lock.root}.inputs.${name}}.locked.url;
in
{
  testReleaseInputsUseVersionedLockedURLs = {
    expr =
      builtins.match "https://releases[.]diabrowser[.]com/release/Dia-[0-9.]+-[0-9]+[.]dmg" (
        lockedUrl "dia"
      ) != null
      &&
        builtins.match "https://github[.]com/Niko1221/Strata/releases/download/v[0-9]+([.][0-9]+)+/SHA256SUMS[.]txt" (
          lockedUrl "strata-release"
        ) != null;
    expected = true;
  };
}

{ files }:
let
  lock = builtins.fromJSON (builtins.readFile files."flake.lock");
  inputs = lock.nodes.${lock.root}.inputs;
  lockedUrl = name: lock.nodes.${inputs.${name}}.locked.url;
  piArchives = builtins.filter (name: builtins.match "pi-roam-(env-.+|node-.+|server)" name != null) (
    builtins.attrNames inputs
  );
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
        ) != null
      && builtins.all (
        name:
        builtins.match "https://dl[.]earendil[.]com/pi-roam/stable/files/.+[.]tar[.]gz" (lockedUrl name)
        != null
      ) piArchives;
    expected = true;
  };
}

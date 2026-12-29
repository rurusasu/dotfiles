{ code, files }:
let
  lock = builtins.fromJSON (builtins.readFile files."flake.lock");
  inputs = lock.nodes.${lock.root}.inputs;
  lockedUrl = name: lock.nodes.${inputs.${name}}.locked.url;
  piArchives = builtins.filter (name: builtins.match "pi-roam-(env-.+|node-.+|server)" name != null) (
    builtins.attrNames inputs
  );
in
{
  testUpdateRecoversNixpkgsAfterAChannelRollback = {
    expr =
      let
        pin = lock.nodes.${inputs.nixpkgs};
        channel = time: pin // { locked.lastModified = time; };
        older = channel (pin.locked.lastModified - 1);
        newer = channel (pin.locked.lastModified + 1);
        policy = code.nix.lock-policy {
          committed = lock;
          working = lock // {
            nodes = lock.nodes // {
              ${inputs.nixpkgs} = older;
            };
          };
          releaseNames = [ ];
        };
      in
      {
        installable = (builtins.tryEval policy.check).success;
        recovered = policy.selectNixpkgs older == pin;
        advanced = policy.selectNixpkgs newer == newer;
      };
    expected = {
      installable = false;
      recovered = true;
      advanced = true;
    };
  };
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

{ fixtures, homeConfigurations }:
let
  homes = with homeConfigurations; [
    darwin
    wsl
    linux
    linuxArm
  ];
  disabled = fixtures.mkHome "x86_64-linux" [
    { programs.pi-roam.enable = false; }
  ];
  installed =
    home:
    builtins.any (
      p: p.drvPath == home.config.programs.pi-roam.package.drvPath
    ) home.config.home.packages;
in
{
  testPiRoamIsInstalledOnDarwinAndLinux = {
    expr = map (home: {
      inherit (home.config.programs.pi-roam) enable;
      installed = installed home;
      supported = builtins.elem home.config.nixpkgs.system home.config.programs.pi-roam.package.meta.platforms;
    }) homes;
    expected = builtins.genList (_: {
      enable = true;
      installed = true;
      supported = true;
    }) 4;
  };
  testPiRoamCanBeDisabled = {
    expr = installed disabled;
    expected = false;
  };
}

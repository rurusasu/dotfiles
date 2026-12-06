{ homeConfigurations }:
{
  testDshUsesNixpkgsAcrossLinuxHomes = {
    expr = map (home: builtins.elem home.pkgs.deepseek-harness home.config.home.packages) [
      homeConfigurations.linux
      homeConfigurations.wsl
      homeConfigurations.linuxArm
    ];
    expected = [
      true
      true
      true
    ];
  };

  testDarwinInstallsDsh = {
    expr =
      let
        home = homeConfigurations.darwin.config;
        inherit (home.programs.deepseek-harness) package;
      in
      {
        inherit (package) pname;
        installed = builtins.elem package home.home.packages;
      };
    expected = {
      pname = "dsh";
      installed = true;
    };
  };
}

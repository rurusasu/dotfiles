{ homeConfigurations }:
let
  inherit (homeConfigurations) homes;
in
{
  testGwqSettingsAcrossHomes = {
    expr = map (home: home.config.programs.gwq.settings) homes;
    expected = map (home: {
      worktree = {
        basedir = home.config.programs.ghq.root;
        auto_mkdir = true;
      };
      naming.template = "{{.Host}}/{{.Owner}}/{{.Repository}}={{.Branch}}";
      cd.launch_shell = false;
    }) homes;
  };
}

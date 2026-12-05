{ fixtures }:
let
  home = fixtures.mkHome "x86_64-linux" [
    {
      programs = {
        ghq = {
          enable = true;
          root = "/tmp/custom-ghq";
        };
        gwq.settings.worktree.basedir = "/tmp/custom-worktrees";
        git.enable = (fixtures.mkPkgs "x86_64-linux").lib.mkForce false;
      };
    }
  ];
in
{
  testGhqRootsWithoutManagedGit = {
    expr = home.config.home.sessionVariables.GHQ_ROOT;
    expected = "/tmp/custom-ghq:/tmp/custom-worktrees";
  };
}

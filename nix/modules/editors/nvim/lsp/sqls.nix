{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.mkIf (
    config.programs.nixvim.enable && config.programs.nixvim.lsp.servers.sqls.enable
  ) [ pkgs.sqls ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      lsp.servers.sqls = {
        enable = true;
        package = null;
        config = {
          root_markers = [
            [
              ".sqls.yml"
              ".git"
            ]
          ];
          cmd.__raw = ''
            function(dispatchers, config)
              local root = config.root_dir
              local path = root and vim.fs.joinpath(root, ".sqls.yml")
              local trusted = path and type(vim.secure.read(path)) == "string"
              -- Unconfigured projects must not inherit the user's default database.
              return vim.lsp.rpc.start(
                { "${lib.getExe pkgs.sqls}", "--config", trusted and path or "/dev/null" },
                dispatchers,
                { cwd = root }
              )
            end
          '';
        };
      };
    };
  };
}

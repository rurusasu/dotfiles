{
  config,
  lib,
  pkgs,
  ...
}:
{
  home =
    lib.mkIf (config.programs.nixvim.enable && config.programs.nixvim.plugins.treesitter.enable)
      {
        packages = [ pkgs.tree-sitter ];
        # 起動後に site が作成されると初回の runtimepath に含まれない。
        activation.nvimTreesitterSite = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run ${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg "${config.xdg.dataHome}/nvim/site"}
        '';
      };

  programs.nixvim =
    { config, lib, ... }:
    {
      config = lib.mkIf config.enable {
        plugins.treesitter = {
          enable = true;
          nixvimInjections = false;
          highlight.enable = true;
          languageRegister = {
            bash = "sh";
            c_sharp = "cs";
            javascript = "javascriptreact";
            tsx = "typescriptreact";
          };
          grammarPackages = with config.plugins.treesitter.package.builtGrammars; [
            bash
            c
            c_sharp
            css
            go
            html
            javascript
            jsdoc
            json
            latex
            lua
            markdown
            markdown_inline
            nix
            python
            query
            regex
            rust
            toml
            tsx
            typescript
            vim
            vimdoc
            yaml
          ];
        };
      };
    };
}

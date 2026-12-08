let
  formatBuffer = ''
    function(event)
      local bufnr = event and event.buf or 0
      local oxfmt = vim.lsp.get_clients({
        bufnr = bufnr,
        name = "oxfmt",
        method = "textDocument/formatting",
      })[1]
      vim.lsp.buf.format({ bufnr = bufnr, name = oxfmt and oxfmt.name, timeout_ms = 10000 })
    end
  '';
in
{
  imports = [
    ./bashls.nix
    ./csharp_ls.nix
    ./gopls.nix
    ./lua_ls.nix
    ./marksman.nix
    ./nixd.nix
    ./oxfmt.nix
    ./oxlint.nix
    ./powershell_es.nix
    ./ruff.nix
    ./rust_analyzer.nix
    ./taplo.nix
    ./tsc.nix
    ./ty.nix
    ./yamlls.nix
  ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      lsp = {
        completion = {
          enable = true;
          settings.autotrigger = true;
        };
        keymaps = [
          {
            key = "gd";
            lspBufAction = "definition";
            options.desc = "Go to definition";
          }
          {
            key = "<leader>rn";
            lspBufAction = "rename";
            options.desc = "Rename";
          }
          {
            key = "<leader>ca";
            lspBufAction = "code_action";
            options.desc = "Code action";
          }
          {
            key = "<leader>f";
            action.__raw = formatBuffer;
            options.desc = "Format";
          }
        ];
      };
      autoGroups.DotfilesLsp.clear = true;
      autoCmd = [
        {
          event = "BufWritePre";
          group = "DotfilesLsp";
          callback.__raw = formatBuffer;
        }
      ];
    };
  };
}

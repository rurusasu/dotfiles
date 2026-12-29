{
  imports = [
    ./bashls.nix
    ./clangd.nix
    ./csharp_ls.nix
    ./cssls.nix
    ./gopls.nix
    ./html.nix
    ./jsonls.nix
    ./lua_ls.nix
    ./marksman.nix
    ./nixd.nix
    ./oxfmt.nix
    ./oxlint.nix
    ./powershell_es.nix
    ./ruff.nix
    ./rumdl.nix
    ./rust_analyzer.nix
    ./sqls.nix
    ./tombi.nix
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
        # VS Code language servers request value suggestions after completing a key.
        servers."*".config.commands."editor.action.triggerSuggest".__raw = ''
          function(_, ctx)
              if vim.api.nvim_get_current_buf() == ctx.bufnr then
                  vim.lsp.completion.get()
              end
          end
        '';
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
            lspBufAction = "format";
            options.desc = "Format";
          }
        ];
      };
      autoGroups.DotfilesLsp.clear = true;
      autoCmd = [
        {
          event = "InsertCharPre";
          group = "DotfilesLsp";
          # tsc rejects trigger characters it did not advertise. Request ordinary
          # completion after the identifier character has reached the buffer.
          callback.__raw = ''
            function(event)
                if not vim.v.char:match("^[%w_]$") or vim.fn.pumvisible() == 1 then return end
                if #vim.lsp.get_clients({ bufnr = event.buf, method = "textDocument/completion" }) == 0 then return end
                vim.schedule(function()
                    if vim.api.nvim_get_current_buf() == event.buf and vim.api.nvim_get_mode().mode == "i" then
                        vim.lsp.completion.get()
                    end
                end)
            end
          '';
        }
        {
          event = "BufWritePre";
          group = "DotfilesLsp";
          callback.__raw = ''
            function(event)
                if #vim.lsp.get_clients({ bufnr = event.buf, method = "textDocument/formatting" }) > 0 then
                    vim.lsp.buf.format({ bufnr = event.buf, timeout_ms = 10000 })
                end
            end
          '';
        }
      ];
    };
  };
}

{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.mkIf (
    config.programs.nixvim.enable && config.programs.nixvim.plugins.crates.enable
  ) [ pkgs.curl ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      plugins.crates = {
        enable = true;
        settings.lsp = {
          enabled = true;
          completion = true;
          on_attach.__raw = ''
            function(_, buf)
                -- Tombi inserts "." and "=" at the cursor, while crates.nvim replaces the whole key.
                local function editing_crate_name()
                    if not vim.api.nvim_get_current_line():match("^%s*[%w_%-]*$") then
                        return false
                    end
                    local header = vim.fn.search([[^\s*\[]], "bnW")
                    return vim.fn.getline(header):match("[%[.%-]dependencies%s*%]")
                end

                local enabled = true
                vim.api.nvim_create_autocmd({ "InsertEnter", "CursorMovedI", "TextChangedP", "InsertLeave" }, {
                    group = vim.api.nvim_create_augroup("DotfilesCrates" .. buf, {}),
                    buffer = buf,
                    callback = function(ev)
                        local want = ev.event == "InsertLeave" or not editing_crate_name()
                        if want == enabled then return end
                        local tombi = vim.lsp.get_clients({ bufnr = buf, name = "tombi" })[1]
                        if tombi then
                            vim.lsp.completion.enable(want, tombi.id, buf, { autotrigger = true })
                            enabled = want
                        end
                    end,
                })
                -- Native omnifunc queries every attached server, including disabled completion sources.
                vim.keymap.set("i", "<C-x><C-o>", vim.lsp.completion.get, { buffer = buf, desc = "LSP completion" })
            end
          '';
        };
      };
    };
  };
}

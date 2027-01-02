{
  config,
  lib,
  pkgs,
  ...
}:
let
  # Dadbod drops SQLite URI parameters when converting a URL to a filename.
  dadbod = pkgs.vimPlugins.vim-dadbod.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace autoload/db/adapter/sqlite.vim \
        --replace-fail "return ['sqlite3', s:path(a:url)]" \
          "return ['sqlite3'] + (get(db#url#parse(a:url).params, 'mode', 'rw') ==# 'ro' ? ['-readonly'] : []) + [s:path(a:url)]"
    '';
  });
in
{
  home.packages =
    lib.mkIf (config.programs.nixvim.enable && config.programs.nixvim.plugins.vim-dadbod.enable)
      [
        pkgs.sqlite.bin
        (lib.getBin pkgs.postgresql)
        pkgs.mysql84.client
      ];

  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      plugins.vim-dadbod = {
        enable = true;
        package = dadbod;
      };
      plugins.vim-dadbod-ui = {
        enable = true;
        package = pkgs.vimPlugins.vim-dadbod-ui.overrideAttrs {
          dependencies = [ dadbod ];
        };
      };
      globals = {
        db_ui_execute_on_save = 0;
        db_ui_use_nvim_notify = 1;
        # DBUI removes string overrides twice at startup. Use its per-node form.
        db_ui_icons = {
          expanded.db = "▾";
          collapsed.db = "▸";
        };
      };
      autoCmd = [
        {
          event = "FileType";
          pattern = "dbui";
          callback.__raw = ''
            function(event)
              for _, key in ipairs({ "<C-j>", "<C-k>" }) do
                if vim.fn.maparg(key, "n", false, true).buffer == 1 then
                  vim.keymap.del("n", key, { buffer = event.buf })
                end
              end
            end
          '';
        }
      ];
      keymaps = [
        {
          mode = "n";
          key = "<leader>db";
          action = "<cmd>DBUIToggle<cr>";
          options.desc = "Toggle database explorer";
        }
      ];
    };
  };
}

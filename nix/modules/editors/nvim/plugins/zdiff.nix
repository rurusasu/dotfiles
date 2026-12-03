{ inputs, ... }:
{
  programs.nixvim =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      imports = [
        (lib.nixvim.plugins.mkNeovimPlugin {
          name = "zdiff";
          maintainers = [ ];
          hasSettings = false;
          callSetup = false;
          package = lib.mkOption {
            type = lib.types.package;
            default = pkgs.vimUtils.buildVimPlugin {
              name = "zdiff.nvim";
              src = inputs.zdiff-nvim;
            };
          };
        })
      ];
      config = lib.mkIf config.enable {
        plugins.zdiff.enable = true;
        keymaps = [
          {
            mode = "n";
            key = "<leader>zd";
            action = "<cmd>Zdiff<cr>";
            options.desc = "Show uncommitted Git changes";
          }
          {
            mode = "n";
            key = "<leader>zD";
            action = "<cmd>Zdiff main<cr>";
            options.desc = "Compare Git changes with main";
          }
        ];
        autoCmd = [
          {
            event = "FileType";
            pattern = "zdiff";
            callback.__raw = ''
              function(event)
                local opts = { buffer = event.buf, silent = true }
                vim.keymap.set("n", "<CR>", "<cmd>ZdiffOpen<cr>", opts)
                vim.keymap.set("n", "<Tab>", "<cmd>ZdiffToggle<cr>", opts)
                vim.keymap.set("n", "R", "<cmd>ZdiffRefresh<cr>", opts)
                vim.keymap.set("n", "q", "<cmd>bdelete<cr>", opts)
              end
            '';
          }
        ];
      };
    };
}

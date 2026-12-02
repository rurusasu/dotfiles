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
          name = "mdeval";
          maintainers = [ ];
          package = lib.mkOption {
            type = lib.types.package;
            default = pkgs.vimUtils.buildVimPlugin {
              name = "mdeval.nvim";
              src = inputs.mdeval-nvim;
            };
          };
        })
      ];
      config = lib.mkIf config.enable {
        plugins.mdeval = {
          enable = true;
          settings.tmp_build_dir.__raw = "vim.fn.tempname()";
        };
        keymaps = [
          {
            mode = "n";
            key = "<leader>me";
            action = "<cmd>MdEval<cr>";
            options.desc = "Evaluate block and insert output";
          }
        ];
      };
    };
}

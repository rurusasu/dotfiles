{
  programs.nixvim =
    { config, lib, ... }:
    {
      config = lib.mkIf config.enable {
        plugins.sniprun = {
          enable = true;
          settings.display = [ "TempFloatingWindow" ];
        };
        keymaps = [
          {
            mode = [
              "n"
              "x"
            ];
            key = "<leader>mr";
            action = "<Plug>SnipRun";
            options.desc = "Run code with SnipRun";
          }
        ];
      };
    };
}

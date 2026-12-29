{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages =
    lib.mkIf (config.programs.nixvim.enable && config.programs.nixvim.lsp.servers.rust_analyzer.enable)
      [
        pkgs.rustup
        (lib.hiPrio pkgs.rust-analyzer)
        (lib.hiPrio pkgs.rustfmt)
      ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      lsp.servers.rust_analyzer = {
        enable = true;
        package = null;
        # Extend triggers before Nixvim enables native completion on LspAttach.
        config.on_init.__raw = ''
          function(client)
              local provider = client.server_capabilities.completionProvider
              if provider then
                  local chars = vim.split("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_", "")
                  provider.triggerCharacters = vim.list_extend(provider.triggerCharacters or {}, chars)
              end
          end
        '';
      };
    };
  };
}

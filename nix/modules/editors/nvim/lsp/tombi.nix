{
  config,
  lib,
  pkgs,
  ...
}:
{
  home.packages = lib.mkIf (
    config.programs.nixvim.enable && config.programs.nixvim.lsp.servers.tombi.enable
  ) [ pkgs.tombi ];
  programs.nixvim = { config, lib, ... }: {
    config = lib.mkIf config.enable {
      lsp.servers.tombi = {
        enable = true;
        package = null;
        # Tombi also pushes syntax errors when formatting fails. Pull diagnostics
        # track edits, while the formatter's separate copy can outlive the error.
        config.handlers."textDocument/publishDiagnostics".__raw = ''
          function(err, params, ctx, config)
              local client = vim.lsp.get_client_by_id(ctx.client_id)
              if client and client:supports_method("textDocument/diagnostic") then
                  return
              end
              return vim.lsp.handlers["textDocument/publishDiagnostics"](err, params, ctx, config)
          end
        '';
        config.settings.tombi = {
          files = {
            include = [ "**/*.toml" ];
            respect-ignore-files = false;
          };
          lsp = {
            completion.enabled = true;
            diagnostic.enabled = true;
            formatting.enabled = true;
          };
          schema.format.rules = {
            array-values-order.enabled = true;
            table-keys-order.enabled = true;
          };
          schemas = [
            {
              path = "tombi://www.schemastore.org/cargo.json";
              include = [ "Cargo.toml" ];
              # Keep dependency tables compatible with TOML 1.0 when features span multiple lines.
              toml-version = "v1.0.0";
              overrides = [
                {
                  targets = [
                    "dependencies"
                    "dev-dependencies"
                    "build-dependencies"
                  ];
                  format.rules.table-keys-order = "ascending";
                }
              ];
            }
          ];
        };
      };
    };
  };
}

{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.programs.deepseek-harness;
  system = pkgs.stdenv.hostPlatform.system;
  llmAgents = inputs.llm-agents;
  llmAgentsPkgs = import llmAgents.inputs.nixpkgs { inherit system; };
  # The flake's packages output evaluates every package to filter by platform.
  dsh = (llmAgents.overlays.shared-nixpkgs llmAgentsPkgs llmAgentsPkgs).llm-agents.dsh;
in
{
  options.programs.deepseek-harness = {
    enable = lib.mkEnableOption "DeepSeek Harness";
    package = lib.mkOption {
      type = lib.types.package;
      default = if pkgs.stdenv.hostPlatform.isDarwin then dsh else pkgs.deepseek-harness;
      description = "DeepSeek Harness package for this platform.";
    };
  };
  config = {
    programs.deepseek-harness.enable = true;
    home.packages = lib.mkIf cfg.enable [ cfg.package ];
  };
}

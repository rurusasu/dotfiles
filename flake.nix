{
  nixConfig = {
    extra-substituters = [
      "https://cache.numtide.com"
      "https://hermes-agent.cachix.org"
    ];
    extra-trusted-public-keys = [
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
      "hermes-agent.cachix.org-1:jN3pjR50Mxi4SESKC/FIMNM6/LCosvPk2VUwzVvebzU="
    ];
  };

  inputs = {
    # Share the cross-platform rolling channel between Linux and Darwin.
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    systems.url = "github:nix-systems/default";
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/master";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-unit = {
      url = "github:nix-community/nix-unit";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    catppuccin = {
      url = "github:catppuccin/nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Follow upstream; flake.lock records the selected source and build toolchain.
    herdr.url = "github:herdrdev/herdr";
    omarchy = {
      url = "github:omacom/omarchy/quattro";
      flake = false;
    };
    # Use the upstream package set unchanged so its binary cache can be used.
    llm-agents.url = "github:numtide/llm-agents.nix";
    mcp-servers.url = "github:natsukium/mcp-servers-nix";
    pstack = {
      url = "github:cursor/plugins";
      flake = false;
    };
    yomiyasu = {
      url = "github:nanaism/yomiyasu";
      flake = false;
    };
    docker-mcp = {
      url = "github:docker/mcp-gateway";
      flake = false;
    };
    # Strata is not in nixpkgs. Pin the complete release asset list, including per-OS hotfixes.
    strata-release = {
      type = "file";
      url = "https://github.com/Niko1221/Strata/releases/latest/download/SHA256SUMS.txt";
      flake = false;
    };
    xurl = {
      url = "github:xdevplatform/xurl";
      flake = false;
    };
    dia = {
      type = "file";
      url = "https://releases.diabrowser.com/release/Dia-latest.dmg";
      flake = false;
    };
    rex = {
      type = "file";
      url = "https://blob.superlogical.com/download/rex-app/stable/latest.dmg";
      flake = false;
    };
    hermes-desktop = {
      type = "file";
      url = "https://hermes-assets.nousresearch.com/releases/stable/release-candidates.json";
      flake = false;
    };
    # task update locks each archive from the rolling Pi Roam manifest.
    pi-roam-server = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-node-linux-arm64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-node-linux-x64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-env-android-arm64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-env-android-x64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-env-darwin-arm64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-env-darwin-x64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-env-linux-arm64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-env-linux-x64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-env-windows-arm64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-env-windows-x64 = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam/stable/manifest.json";
      flake = false;
    };
    pi-roam-darwin = {
      type = "file";
      url = "https://dl.earendil.com/pi-roam-mac/stable/download";
      flake = false;
    };
    zvec-grep-linux-x64 = {
      type = "file";
      url = "https://registry.npmjs.org/@zvec/zvec-grep-linux-x64-gnu/latest";
      flake = false;
    };
    zvec-grep-linux-arm64 = {
      type = "file";
      url = "https://registry.npmjs.org/@zvec/zvec-grep-linux-arm64-gnu/latest";
      flake = false;
    };
    zvec-grep-darwin-arm64 = {
      type = "file";
      url = "https://registry.npmjs.org/@zvec/zvec-grep-darwin-arm64/latest";
      flake = false;
    };
    drawio-mcp = {
      url = "github:jgraph/drawio-mcp";
      flake = false;
    };
    steam-darwin = {
      type = "file";
      url = "https://cdn.akamai.steamstatic.com/client/installer/steam.dmg";
      flake = false;
    };
    google-drive = {
      type = "file";
      url = "https://dl.google.com/drive-file-stream/GoogleDrive.dmg";
      flake = false;
    };
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    mdeval-nvim = {
      url = "github:jubnzv/mdeval.nvim";
      flake = false;
    };
    zdiff-nvim = {
      url = "github:martindur/zdiff.nvim";
      flake = false;
    };
    oil-git-nvim = {
      url = "github:malewicz1337/oil-git.nvim";
      flake = false;
    };
    modes-nvim = {
      url = "github:mvllow/modes.nvim";
      flake = false;
    };
    hermes-lcm = {
      url = "github:stephenschoettler/hermes-lcm";
      flake = false;
    };
    hermes-agent = {
      # Keep the upstream package and its complete locked dependency graph intact.
      # Following this repository's nixpkgs changes derivations and cache identities.
      # task update resolves the latest stable release and records it in flake.lock.
      url = "github:NousResearch/hermes-agent";
    };
  };

  outputs =
    { flake-parts, ... }@inputs:
    let
      stateVersions = {
        home = "26.05";
        darwin = 6;
        nixos = "26.05";
      };
      defaults = import ./nix/defaults.nix inputs;
    in
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        inputs.nix-unit.modules.flake.default
        inputs.treefmt-nix.flakeModule
        ./nix/modules/formatters
        ./nix/tests
      ];

      # Current nixpkgs supports Apple Silicon macOS, not x86_64-darwin.
      systems = builtins.filter (system: system != "x86_64-darwin") (import inputs.systems);

      inherit (defaults) perSystem;

      flake = defaults.configurations // {
        lib = { inherit stateVersions; };
      };
    };
}

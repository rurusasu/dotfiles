{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  packages = import ../mcp-packages.nix { inherit inputs pkgs; };
  secretConfig = config.dotfiles.onePassword.secrets;
  inherit (secretConfig) references;
  referenceCatalog = "${config.xdg.configHome}/mcp/onepassword.json";
  dockerConfig =
    config.home.sessionVariables.DOCKER_CONFIG or (throw "Docker MCP requires DOCKER_CONFIG");
  secretsFile =
    assert lib.assertMsg (dockerConfig != "") "Docker MCP requires a non-empty DOCKER_CONFIG";
    "${dockerConfig}/mcp/secrets.env";
  hermesHome = config.services.hermes-agent.hermesHome;
  tokenDirectory = "${config.xdg.stateHome}/mcp";
  tokenFile = "${tokenDirectory}/shared-token";
  socketFile = name: "${tokenDirectory}/${name}.sock";
  backends = {
    chrome = {
      port = 8765;
      command = lib.getExe packages.chrome-devtools-mcp;
      args = [
        "--executable-path=${
          lib.getExe (
            if config.programs.chromium.enable && config.programs.chromium.finalPackage != null then
              config.programs.chromium.finalPackage
            else
              pkgs.google-chrome
          )
        }"
        "--user-data-dir=${hermesHome}/.browser"
        "--headless"
        "--no-usage-statistics"
      ];
      env = { };
    };
    xapi = {
      port = 8766;
      command = lib.getExe packages.hermes-xapi;
      args = [ "mcp" ];
      env = {
        HERMES_DATA_DIR = hermesHome;
        DOTFILES_HERMES_OP_EXECUTABLE = lib.getExe pkgs._1password-cli;
        DOTFILES_MCP_ONEPASSWORD_CONFIG = referenceCatalog;
        OP_LOAD_DESKTOP_APP_SETTINGS = "false";
      };
    };
  };
  services = lib.mapAttrs' (
    name: backend:
    lib.nameValuePair "mcp-${name}" {
      command = [
        (lib.getExe packages.mcp-proxy)
        "--host"
        "127.0.0.1"
        "--port"
        (toString backend.port)
        "--auth-token-file"
        tokenFile
        "--unix-socket"
        (socketFile name)
        "--pass-environment"
        "--"
        backend.command
      ]
      ++ backend.args;
      environment = {
        HOME = config.home.homeDirectory;
      }
      // backend.env;
    }
  ) backends;
  clients = lib.mapAttrs (
    name: backend:
    pkgs.writeShellScriptBin "mcp-${name}-client" ''
      set -eu
      API_ACCESS_TOKEN="$(${pkgs.coreutils}/bin/cat ${lib.escapeShellArg tokenFile})"
      test -n "$API_ACCESS_TOKEN"
      export API_ACCESS_TOKEN
      exec ${lib.getExe packages.mcp-proxy} --transport streamablehttp \
        --unix-socket ${lib.escapeShellArg (socketFile name)} \
        http://127.0.0.1:${toString backend.port}/mcp
    ''
  ) backends;
in
{
  config = lib.mkMerge [
    { programs.mcp.enable = true; }
    (lib.mkIf config.programs.mcp.enable {
      xdg.configFile."mcp/onepassword.json".source =
        (pkgs.formats.json { }).generate "mcp-onepassword.json"
          {
            account = config.dotfiles.onePassword.account;
            dockerMcp = {
              "exa.api_key" = references.exaApiKey;
              "firecrawl.api_key" = references.firecrawlApiKey;
              "github.personal_access_token" = references.githubToken;
              "tavily.api_token" = references.tavilyApiToken;
            };
            xapi = {
              inherit (secretConfig.xapi) vault item;
              serviceAccountTokenRef = references.serviceAccountToken;
            };
          };
      home = {
        sessionVariables.DOCKER_CONFIG = config.home.homeDirectory + "/.docker";
        packages = [
          packages.docker-mcp
          packages.xurl
          packages.hermes-xapi
          pkgs._1password-cli
          pkgs.jq
          pkgs.coreutils
        ]
        ++ lib.attrValues clients;
        # xurl fixes its credential path at ~/.xurl; share the Hermes cache directly.
        file.".xurl".source = config.lib.file.mkOutOfStoreSymlink "${hermesHome}/.xurl";
        activation.prepareXurlDirectory =
          lib.hm.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ]
            ''
              run ${pkgs.coreutils}/bin/install -d -m 0700 ${lib.escapeShellArg "${hermesHome}/.xurl"}
            '';
        activation.prepareMcpToken = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          run ${pkgs.coreutils}/bin/install -d -m 0700 ${lib.escapeShellArg tokenDirectory}
          if [[ ! -e ${lib.escapeShellArg tokenFile} ]]; then
            run ${pkgs.bash}/bin/bash -c ${lib.escapeShellArg ''
              umask 077
              ${pkgs.openssl}/bin/openssl rand -hex 32 > ${lib.escapeShellArg tokenFile}
            ''}
          fi
          run ${pkgs.coreutils}/bin/chmod 0600 ${lib.escapeShellArg tokenFile}
        '';
      };

      # Both clients share one browser profile and one in-memory OAuth token store.
      # Home Manager starts these services after installing their configuration links.
      systemd.user.services = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (
        lib.mapAttrs (name: service: {
          Unit.Description = "Shared ${name} server";
          Unit.ConditionFileNotEmpty = lib.mkIf (name == "mcp-xapi") "${hermesHome}/.op.env";
          Service = {
            ExecStart = lib.escapeShellArgs service.command;
            Environment = lib.mapAttrsToList (name: value: "${name}=${value}") service.environment;
            Restart = "on-failure";
            RestartSec = 10;
          };
          Install.WantedBy = [ "default.target" ];
        }) services
      );
      launchd.agents = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin (
        lib.mapAttrs (name: service: {
          enable = true;
          config = {
            ProgramArguments = service.command;
            EnvironmentVariables = service.environment;
            KeepAlive = true;
            RunAtLoad = true;
            ThrottleInterval = 10;
            ProcessType = "Background";
            StandardOutPath = "${hermesHome}/${name}.log";
            StandardErrorPath = "${hermesHome}/${name}.log";
          };
        }) services
      );

      programs.mcp.servers =
        lib.mapAttrs (name: _: {
          # The adapter reads the secret at runtime, for both Codex and Hermes.
          command = lib.getExe clients.${name};
        }) backends
        // {
          MCP_DOCKER = {
            command = lib.getExe packages.docker-mcp;
            env.DOCKER_CONFIG = dockerConfig;
            args = [
              "gateway"
              "run"
              "--secrets"
              secretsFile
              "--servers"
              "context7,deepwiki,exa,firecrawl,github-official,obsidian,playwright,tavily"
            ];
            startup_timeout_sec = 30;
          };
          pipedream = {
            url = "https://mcp.pipedream.net/v2";
            auth = "oauth";
          };
        };
    })
  ];
}

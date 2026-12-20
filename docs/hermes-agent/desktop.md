# Hermes Desktop and Agent

## Installation and launch

`nix/modules/ai_agents/hermes/default.nix` imports the official Home Manager
module for `services.hermes-agent` settings and the native gateway service
(systemd on Linux, launchd on macOS). The Hermes module selects how to install
Desktop and Agent on each OS.
Desktop uses the local gateway; Discord is explicitly disabled and no Discord
credentials are fetched. Gateway profile multiplexing follows upstream's startup policy; Nix does not
declare or rewrite that runtime setting.

The root provider and default model are declared in
`services.hermes-agent.settings.model`: `openai-codex` and `gpt-6.1-sol`.
Hermes keeps its OAuth credentials in its private runtime auth store. In a
Home Manager installation, the model picker may authenticate successfully but
refuse to save the default model; update the Nix settings and apply them instead.
An unset model can fail local-session policy validation as `storage_unavailable`.

On Linux and WSL, Home Manager installs Agent and Desktop from the official
Hermes flake. `task update` updates that source pin in `flake.lock`. Windows
uses the WSL installation.

On Apple Silicon macOS, Nix installs the signed app from the official DMG.
Finder opens `~/Applications/Hermes Agent.app`, a link to the Nix store
bundle. The GUI, CLI, and launchd gateway all use that bundle's Agent and
Python. To update macOS, use the versioned Apple Silicon DMG from the
[official stable release](https://github.com/NousResearch/hermes-agent/releases/latest).
Check its SHA-256 against the [release manifest](https://hermes-assets.nousresearch.com/releases/stable/release-candidates.json).
Update the version, URL and hash in `nix/modules/ai_agents/hermes/package-darwin.nix`
and apply Nix. Canary downloads expire and can break clean builds.

Apply the usual Nix/Home Manager configuration, then launch Desktop:

```bash
hermes-desktop
hermes gateway status
```

The external LCM plugin is supplied
through `extraPlugins = [ inputs.hermes-lcm ]` because it is not bundled with Hermes.
Update its source with `nix flake update hermes-lcm`.
Hermes root settings convert the shared `programs.mcp.servers` definitions in
`nix/modules/ai_agents/mcp/default.nix` into the official typed
`services.hermes-agent.mcpServers` option.

## Profiles

Home Manager manages root settings. Each named profile's Git source owns its
`config.yaml` and individual `op://` references. Use the official
`hermes profile install <source>` command with a Git URL or a local profile
directory, including a profile subdirectory in a local monorepo. The installer
uses `manifest.name`; subsequent updates use `hermes profile update`.
Named profiles do not inherit root MCP settings. Their Git configuration must
reference the shared gateway or declare the corresponding MCP server URL.
Use `command: mcp-chrome-client` and `command: mcp-xapi-client` for the shared
services. These stdio adapters load a private runtime token; unauthenticated
loopback URLs cannot access either service.

```bash
hermes profile install --help
hermes profile update --help
```

A shared profile monorepo has not been created or migrated; its URL is undecided.
Git uses the existing SSH configuration. See [1Password](onepassword.md) for
secret references and Pipedream OAuth.

## Runtime data

Hermes `.env`, authentication, sessions, and memory remain in their current
storage. Chrome and X API MCP run as shared native `mcp-chrome` and `mcp-xapi`
services, independent of the Hermes gateway. Clients use authenticated stdio
adapters to reach HTTP over owner-private Unix sockets; each service keeps one stdio child. Chrome runs headless using
the root Hermes `.browser` profile; native xurl accesses
the existing root `.xurl` cache through Home Manager's `~/.xurl` link.
Conflicting existing xurl paths stop activation.

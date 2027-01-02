# Dotfiles

[![NixOS](https://img.shields.io/badge/NixOS-26.05-5277C3?logo=nixos&logoColor=white)](https://nixos.org/)
[![Home Manager](https://img.shields.io/badge/Home_Manager-Nix-5277C3?logo=nixos&logoColor=white)](https://github.com/nix-community/home-manager)
[![WSL](https://img.shields.io/badge/WSL-2-0078D6?logo=windows&logoColor=white)](https://docs.microsoft.com/en-us/windows/wsl/)
[![Bootstrap CI](https://github.com/rurusasu/dotfiles/actions/workflows/ci-nix.yml/badge.svg)](https://github.com/rurusasu/dotfiles/actions/workflows/ci-nix.yml)
[![Chezmoi CI](https://github.com/rurusasu/dotfiles/actions/workflows/ci-chezmoi.yml/badge.svg)](https://github.com/rurusasu/dotfiles/actions/workflows/ci-chezmoi.yml)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

Windows の GUI アプリと、macOS、NixOS、Ubuntu、Debian の環境を管理する個人用 dotfiles リポジトリです。Unix のパッケージ導入と設定は Nix module / Home Manager、Windows の GUI 導入は独立した WinGet manifest、ユーザー設定は chezmoi、OS サービスは各プラットフォームの宣言レイヤーで管理します。Windows installer は NixOS-WSL の導入と設定適用も行います。

## 技術スタック

| Category           | Technology                                               |
| ------------------ | -------------------------------------------------------- |
| OS                 | Windows + NixOS-WSL, macOS, NixOS, Ubuntu, Debian        |
| Packages           | Unix: Nix modules (`nix/modules/`)、Windows: WinGet JSON |
| System convergence | winget handlers, nix-darwin, NixOS                       |
| User environment   | Home Manager + chezmoi                                   |
| Editors            | Neovim (Nixvim)                                          |
| Containers         | Rootless Podman + podman-compose + Lazydocker            |
| Formatter          | treefmt-nix                                              |

## クイックスタート

clone 後、OS ごとの入口を実行します。Unix の installer は Nix、OS パッケージ、
Home Manager を適用します。Windows の installer は GUI アプリの導入・更新と NixOS-WSL の設定適用を行います。
Unix の Full support 構成では最後に runtime acceptance も実行します。途中で失敗した場合も
同じコマンドを再実行できます。

macOS / Linux の `./install.sh` は、Nix が未導入なら初回だけ導入し、
その後は `flake.lock` に固定された依存で OS の Nix 構成を `switch` します。
WSL も inputs を更新せず反映します。不足・不整合な lock は反映前に失敗します。
リポジトリの pull / merge は別途行います。

- macOS: lock 済みの nix-darwin / Home Manager と公式 PKGを反映します。
- Linux / NixOS: lock 済みの OS 構成と Home Manager を反映します。
- Windows: GUI profile のアプリを既存の WinGet で install / upgrade し、NixOS-WSL を導入・設定します。
  WSL の反映後に Windows chezmoi を適用します。WSL 基盤の有効化だけ管理者権限で行います。

```bash
# flake inputs を更新し、変更した lock を commit / PR で CI 検証する
task update
```

`./install.sh --update-inputs` でも依存だけを更新できます。Task が未導入の場合は同じ更新スクリプトを直接実行します。
更新時は全対応 OS の `nix-unit` のビルド定義を評価し、失敗した場合は元の lock を残します。
Git の作業ツリーでは、`flake.lock` に未コミットの変更があると通常のインストールは停止します。

Nix で導入するツールの版は `flake.lock` で一元管理します。`task update` は公式の配布情報から版付き URL とハッシュも解決します。
CI が成功した source と lock を `./install.sh` / installer で適用します。適用時に依存を再更新しません。
`nrt` / `nrb` の test / boot も同じ lock を使い、不足・不整合な lock は拒否します。
WinGet とアプリ自身が更新する可変部分やホスト固有設定の保証範囲は [CI の説明](docs/ci/README.md) を参照してください。

Codex CLI の個別インストールは行わず、ChatGPT アプリ付属の CLI を使います。
単純な CLI の有効化・package 宣言は `nix/defaults.nix` に直接書きます。設定・package override・生成・連携を持つアプリは `nix/modules/` にまとめます。
ユーザー環境の Python は Hermes 同梱の interpreter を使います。uv はプロジェクトの依存管理に使い、Python を別途インストールしません。
Windows の GUI profile は Node.js/npm や dsh を導入しません。
pnpm と Bun は導入しません。

### Windows

既存の PowerShell と WinGet が必要です。PowerShell または Command Prompt で実行します。

```powershell
git clone https://github.com/rurusasu/dotfiles.git
cd dotfiles
task install
```

初回から `.\install.cmd` だけで実行できます。PowerShell が WinGet の master `chezmoi/winget/packages.json` を先に適用し、Task も通常のパッケージとして導入します。

通常は `task install` を実行します。宣言済みの GUI アプリを導入・更新した後、NixOS-WSL の導入、checkout の同期、lock 済みの NixOS/Home Manager の反映、Windows chezmoi の適用を順に行います。Nix の反映は WSL phase で一度だけ実行します。Windows Terminal も対象です。
既存の NixOS ディストリビューションと保存済み `stateVersion` は再利用します。WSL 基盤が未導入の場合だけ UAC で有効化し、再起動後の再実行を案内します。登録と設定適用は元のユーザーで行います。
Windows の CLI パッケージ一括導入、Docker Desktop 連携、VHDX 拡張は実行しません。
既存ソフトウェアのアンインストールや古い Startup ショートカットの削除も行いません。

GUI アプリだけをセットアップする場合は、WSL を呼び出さず次を実行します。

```powershell
.\install.cmd -Phase Winget
```

WinGet の master 適用は `install.ps1` の1か所だけが担当します。`task install` も同じ PowerShell 入口を使います。master 適用後は `INSTALL_STAGE=apply` で Taskfile の `install:apply` に進み、WSL → chezmoi の順に実行します。WinGet の再実行や更新・反映の重複はありません。
既定の登録名は `NixOS`、同期方式は `link` です。起動補助の `-DistroName`、`-InstallDir`、`-ReleaseTag`、`-SyncMode`、`-SyncBack`、`-ForcePostInstall` で指定できます。
実行例と同期・stateVersion の注意点は [NixOS-WSL インストール](./docs/nix/nixos-wsl-install.md)を参照してください。

### macOS (Apple Silicon)

macOS 26 以降の Apple Silicon Mac で実行します。Nix のシステムコンポーネントを
導入するため、初回は管理者パスワードの入力が必要です。

```bash
git clone https://github.com/rurusasu/dotfiles.git
cd dotfiles
./install.sh
```

`./install.sh` は宣言済みの macOS パッケージ、Podman machine と native Hermes を
適用します。機能別の選択フラグは不要です。
ログインユーザーで実行すると、そのアカウントを `system.primaryUser` に設定し、
Home Manager と公式 PKG の適用にも使用します。スクリプト自体に `sudo` は付けません。
Podman のユーザー設定と API は [`nix/modules/podman/`](./nix/modules/podman/) が管理します。
Linux / WSL はユーザー用ソケット、macOS は Home Manager の標準 Podman machine を使います。
`lazydocker` はその API に接続します。Compose は `podman compose` で実行します。
1Password の環境変数は Home Manager が管理します。

macOS / Linux で Nix が未導入の場合は、[公式の Nix Installer](https://nix.dev/install-nix) を使います。
macOS / NixOS / WSL の `nix.package` と standalone Home Manager の CLI・GC は
`pkgs.nixVersions.latest` に統一します。具体的なバージョンは `flake.lock` の nixpkgs で決まります。
macOS のアプリを GC で削除する際の[権限エラーを修正した Nix 2.36](https://nix.dev/manual/nix/2.36/release-notes/rl-2.36.html) 以降を使います。
既存の環境では nix-darwin / NixOS の反映で CLI と daemon が切り替わります。
standalone Home Manager は CLI を切り替え、既存の daemon は従来の導入方法で管理します。

macOS では nix-darwin がシステムと Nix 管理のアプリを反映します。
アンインストール時は先に `darwin-uninstaller` で nix-darwin を解除します。
Nix 環境を削除する場合は必要な設定・データを退避し、[導入方法に対応する手順](https://nix.dev/manual/nix/stable/installation/uninstall.html)を使います。
NixOS / WSL は OS が Nix を管理するため、Nix Installer のアンインストール対象外です。

macOS / Linux 構成では、`nix/modules/ai_agents/hermes/` が upstream の Home Manager
module を使い、Hermes CLI・Desktop・native gateway の導入と設定を管理します。Linux は native NixOS、WSLg、standalone Home Manager で利用できます。
gateway は Nix/Home Manager が管理する native per-user service として起動します。
Codex と root Hermes は共通の MCP 定義から、native `mcp-chrome` / `mcp-xapi`
service に HTTP で接続します。各 service が1つの stdio process を保持し、既存の
`http://127.0.0.1:8765/mcp` / `http://127.0.0.1:8766/mcp` を使います。ブラウザは
headless のため display や WSLg は不要です。Chrome DevTools MCP は `mcp-servers` input の
既製 Nix package、xurl は `xurl` input に固定した upstream source を使い、
通常の `task update` で更新します。
既存の `~/.hermes/.browser` と `~/.hermes/.xurl` は保持します。native xurl の
`~/.xurl` は Home Manager が XDG 経由で既存 cache へリンクし、既存実体との衝突では
反映を停止します。MCP service は Linux の systemd user service / macOS の launchd が
管理します。Hermes 用 Docker Agent / Dashboard / browser / X API sidecar は
削除済みです。既存の Docker volume と Hermes の runtime state はそのまま保持します。

詳細は [Hermes Desktop の運用](./docs/hermes-agent/desktop.md) を参照してください。

Tart CLI は通常の macOS activation には含めません。Tart CLI と Task を用意した開発環境で次を実行します。約25GBの VM image は `task tart:prepare` で初回だけ取得します。

```bash
task tart:prepare
task tart:run
```

`task tart:prepare` は `TART_HOME`（既定値 `~/.tart`）の空き容量を確認し、`tahoe-base` が既に存在する場合は再取得せず終了します。image、VM 名、必要空き容量は次で変更できます。

`task tart:run` は VM を起動し、 GitHub `main` の
commit hash を取得します。VM に最後に正常適用した hash と一致すれば何もせず、
更新時だけ `~/.dotfiles` を更新して、通常の `install.sh` で macOS のアプリと
OS・Home Manager 設定をまとめて適用します。Tart 専用の最小パッケージ
集合やインストーラーは持ちません。適用に失敗した場合は hash を進めないため次回に再試行
されます。

既存 guest の旧専用 CLI profile は、OS 管理のコマンドを確認した後に移行します。
旧 profile を指す管理済みリンクだけを削除し、通常ファイル・別のリンク・
Nix store のパッケージ本体は削除しません。

```bash
DOTFILES_TART_IMAGE=ghcr.io/cirruslabs/macos-tahoe-base:latest \
DOTFILES_TART_VM_NAME=tahoe-base \
DOTFILES_TART_MIN_FREE_GIB=40 \
task tart:prepare
```

`latest` image の更新は通常の dotfiles activation では自動実行しません。既存 VM を更新する場合は、必要な VM の退避・削除を確認してから明示的に再作成してください。

### Linux / NixOS

Linux では同じ入口が `/etc/NIXOS` を見て自動振り分けします。

```bash
git clone https://github.com/rurusasu/dotfiles.git
cd dotfiles
./install.sh
```

- NixOS: `nixos-rebuild switch` に Home Manager と Podman の OS 基盤を含めます。
- その他の Linux（Ubuntu / Debian など）: Nix を必要に応じて導入し、Home Manager を適用します。初回の Nix Installer は管理者権限で daemon・ビルド用アカウントを構成します。その後の Home Manager は Podman API を含むユーザー環境を管理します。Rootless Podman に必要な subordinate UID/GID と user namespace はホスト側で用意します。

native NixOS 構成は `/etc/nixos/hardware-configuration.nix` がある場合だけ公開します。ユーザー名は `nix/home/settings.nix`、各 stateVersion は `flake.nix` で管理します。

### 成功条件と CI

CI は GitHub-hosted Actions で実行します。Nix の option・package・flake output は `nix-unit`、shell の installer 契約は Bats、Windows の契約は PowerShell/Pester で検証します。NixOS は hosted VM で本番 installer の反映と reboot 後の CLI・service・health を確認し、macOS と Windows / WSL も対象 OS の本番手順で反映・起動を確認します。CI の producer・lint は同じ `flake.lock` の薄い `.#ci` 環境でツールを管理します。工程と成果物の境界は [CI の実行環境](docs/ci/README.md) を参照してください。

GitHub-hosted macOS / Windows の host OS 自体の reboot は対象外で、service または新しい login / profile session を確認します。非 NixOS Linux の standalone Home Manager は build と installer contract の対象です。

## 方針

Unix の導入とアプリ設定は `nix/modules/`、Windows の導入情報は `chezmoi/winget/packages.json` で管理します。chezmoi は Windows 専用の設定を配布します。Unix の Codex、shell、Git、terminal、editor などは Home Manager が管理します。

- OS 基盤設定: `nix/hosts/`、ユーザー基盤設定: `nix/home/`、アプリ設定: `nix/modules/`
- Home Manager: 同じ `home-manager.sharedModules` を統合構成と standalone で共有
- OS 選択: 末尾の構成登録で `specialArgs.platform` を指定
- Windows のユーザー設定: `chezmoi/`
- Unix CLI / GUI の導入・設定・連携・専用の実行依存: `nix/modules/` のアプリごとの module。有効化も各 module 内で宣言。Windows の GUI 導入: `chezmoi/winget/packages.json`

Unix CLI / GUI はアプリごとの module が package 選択・設定・連携・専用の実行依存を所有します。module のないアプリを home の package list で追加導入しません。共通・OS 基盤構成は hosts、アプリの OS 差分は各 module が所有します。
通常の CLI・GUI とユーザー設定は Home Manager、OS 固有の設定・権限・システムサービス・連携は `nix/hosts/`、Windows の導入情報は独立した manifest が管理します。
詳細は [パッケージ管理の分割方針](./docs/nix/package-management.md#分割の理由と編集先) を参照してください。

## ディレクトリ構造

詳細は [docs/architecture.md](./docs/architecture.md) を参照。

```
dotfiles/
├── chezmoi/                # Windows settings and package manifest (chezmoi)
├── nix/                    # NixOS configuration
├── scripts/                # Shell/PowerShell scripts
├── docs/                   # Documentation
├── Taskfile.yml            # Task runner
├── taskfiles/              # Feature-scoped Taskfiles
├── install.sh              # macOS / NixOS / Ubuntu / Debian launcher
├── install.cmd             # Windows launcher for install.ps1
├── scripts/powershell/install.ps1 # Windows GUI + NixOS-WSL installer entrypoint
└── flake.nix               # Nix flake entry point
```

OS 設定は `nix/hosts/`、Home Manager の共通設定は `nix/home/` に置きます。
`nix/defaults.nix` は公開構成を接続し、CPU architecture は `system` 引数で選択します。

```text
nix/defaults.nix
├── perSystem                  # platform rebuild commands
└── configurations             # public Darwin / NixOS / Home Manager outputs
```

`nix/home/keybindings/` は共通キー配列、`nix/modules/` はアプリの設定・サービス・生成関数を保持します。
`nix/hosts/` は OS 基盤設定、`nix/home/` はユーザー設定とアプリの選択を担当します。

## 日常の使い方

### 設定の更新

WSL 内で実行:

```bash
# lock 済みの NixOS 構成を反映
./install.sh

# installer も同じ lock を反映
~/.dotfiles/install.sh
```

Windows 側のファイルを編集すると、`~/.dotfiles` シンボリックリンク経由で即座に WSL から参照可能。

### ターミナル設定を Windows に適用

`task install` は WSL の反映に続いて Windows chezmoi を適用します。設定だけを再適用する場合は `task chezmoi` を使います。詳細は [docs/chezmoi/](./docs/chezmoi/) を参照。

```powershell
# GitHub から直接取得（クローン不要・推奨）
winget install -e --id twpayne.chezmoi
chezmoi init rurusasu/dotfiles --source-path chezmoi && chezmoi apply

# 同梱スクリプトで一括適用
.\scripts\powershell\apply-chezmoi.ps1 -InstallChezmoi
```

## フォーマット (treefmt)

以下を treefmt で整形します:

- Nix: `nixfmt`
- JSON/YAML: `oxfmt`
- TOML: `taplo`
- Lua: `stylua`
- Shell: `shfmt`
- PowerShell: `pwsh` + `PSScriptAnalyzer`

```bash
nix fmt
```

Markdown も dprint で自動整形します。設定とプラグインは Nix で管理します。

pre-commit を使う場合:

```bash
pre-commit install
```

PowerShell (.ps1) の整形は PSScriptAnalyzer の `Invoke-Formatter` を使用します:

```powershell
pwsh -NoProfile -Command "Install-Module PSScriptAnalyzer -Scope CurrentUser"
```

TOML・Lua・JSON/YAML・Markdown の整形設定は [nix/modules/formatters/default.nix](nix/modules/formatters/default.nix) に宣言します。
設定ファイルは Nix store に生成され、`nix fmt` と `nix develop` 内の `treefmt` が直接参照します。

## WSL 設定 (.wslconfig)

`.wslconfig` は `chezmoi/wsl/.wslconfig` で管理し、以下で適用:

```powershell
.\scripts\powershell\update-wslconfig.ps1
wsl --shutdown
```

## キーパス

| Location                    | Description                             |
| --------------------------- | --------------------------------------- |
| `~/.dotfiles`               | Windows dotfiles へのシンボリックリンク |
| `nixosConfigurations.nixos` | WSL ホスト用 Flake attribute            |
| `chezmoi/`                  | User dotfiles (chezmoi source)          |

## ターミナル設定

設定の配置は [ディレクトリ構造](./docs/chezmoi/structure.md)、デスクトップとターミナルの操作範囲は [キーバインド統一方針](./docs/chezmoi/keybindings.md) を参照。

### Windows Terminal

- 設定ソース: `chezmoi/AppData/Local/Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState/modify_settings.json`
- PowerShell 7 を既定にし、WSL が自動生成する `NixOS` プロファイルを使用
- 既存のプロファイルとキーバインドを保ちながら設定を適用
- タブ・ペイン操作は Windows Terminal 標準のキー操作を使用（常駐キー変換は不要）

### Ghostty / Herdr（Unix）

- Ghostty の設定: `nix/modules/terminals/ghostty/default.nix`。分割・タブ操作キーは割り当てない
- Herdr の設定: `nix/modules/terminals/herdr/default.nix`。タブ・ペイン・セッションを `Ctrl+Space` prefix で操作

## トラブルシューティング

### ビルドエラー

ホスト名が `nixos` の WSL では、構成名の `#nixos` を省略できます。

```bash
# ドライランでエラーを確認
sudo nixos-rebuild dry-build --flake ~/.dotfiles --impure
```

### installer が途中で停止した

同じ installer を再実行すると、完了済みの宣言状態を再利用して停止した phase から収束できます。runtime だけを再確認する場合:

```bash
hermes gateway status
podman info
```

NixOS では `readlink /run/current-system`、`nixos-rebuild list-generations` を確認します。Linux 共通の Podman API は `systemctl --user status podman.socket podman.service`、standalone Home Manager は `home-manager generations` で確認します。macOS は `darwin-rebuild --list-generations` と `podman machine list` を確認します。Windows は PowerShell / WinGet / WSL とエラー内容を確認して installer を再実行します。WSL の個別 setup は [NixOS-WSL インストール](./docs/nix/nixos-wsl-install.md)を参照してください。

```powershell
.\install.cmd
```

### Windows Terminal 設定が反映されない

1. Windows で `chezmoi apply` を実行
2. Windows Terminal を再起動

# アーキテクチャ

このリポジトリの全体アーキテクチャと設計について説明します。

## 設計原則

**「OS ごとに 1 コマンドで同じ開発環境へ収束する」** を目標に、以下の原則で管理する。

1. **Unix の導入・設定は Nix module、Windows の導入情報は独立した manifest**
   - Unix CLI / GUI の導入・package 選択・設定・連携・専用の実行依存をアプリごとの module にまとめ、実アプリ module を imports に明示し、各 module 内で原則 enable = true を宣言
   - アプリの有効化も各 module 内で行い、home にアプリ一覧を置かない。
   - アプリ固有の OS 連携も各 module が所有し、OS 基盤設定だけを hosts に置く。Steam と Google Drive も公式配布物を Nix で管理する。
   - Windows は `chezmoi/winget/packages.json` を直接管理し、GUI アプリを導入
   - 機能と OS の所有境界は [分割の理由と編集先](./nix/package-management.md#分割の理由と編集先) を参照
2. **ユーザー設定は Unix と Windows の責務を分離**
   - Unix の Codex、shell、Git、terminal、editor は Home Manager が管理
   - chezmoi は Windows 専用で、Unix にはファイルもスクリプトも配布しない
   - 共通 action/key は `nix/home/keybindings/bindings.nix`、アプリの設定・生成関数は `nix/modules/`、OS 基盤設定は `nix/hosts/`、アプリの有効化は各 module に置く。Windows の WSL アプリ起動キーも共通定義から生成し、chezmoi が反映する。[責務と対応範囲](./chezmoi/omarchy.md)
3. **システム収束は OS に適した宣言レイヤーへ分離**
   - Windows: PowerShell handlers + winget
   - macOS: nix-darwin
   - 非 NixOS Linux: standalone Home Manager（ユーザー環境のみ、OS service は管理しない）
   - NixOS/WSL: NixOS module
4. **Full support は runtime acceptance までを契約に含める**
   - Unix では必須 CLI、コンテナ構成では Podman と Compose も確認。Windows は GUI アプリの導入検証だけを行う
   - installer は同じコマンドを安全に再実行できる

## 全体構造

```
dotfiles/
├── nix/                    # Cross-platform declarative configuration
│   ├── home/               # Shared Home Manager configuration
│   │   ├── settings.nix    # Home Manager identity and state version
│   │   └── keybindings/    # Shared keys
│   ├── hosts/              # OS-specific system configuration
│   ├── defaults.nix        # Flake output assembly and configuration registration
│   ├── modules/            # App-owned packages, settings, integrations and dependencies
│   │   ├── formatters/     # treefmt configuration and formatter dependencies
│   │   └── editors/nvim/   # Neovim, plugins, LSPs and runtime/toolchains
│   └── tests/
│       ├── discover.nix    # Recursive unit/build discovery, no per-test registry
│       ├── unit/           # *.nix: nix-unit expressions and configuration values
│       ├── build/          # *.check.nix: named build, runtime, and artifact checks
│       └── fixtures/       # Shared test inputs
├── chezmoi/                # Windows settings, package manifest and appearance export
├── scripts/                # All scripts
│   ├── sh/                 # Shell scripts (Linux/WSL)
│   └── powershell/         # PowerShell scripts (Windows)
├── docs/                   # Documentation
├── Taskfile.yml            # Task runner (WSL 経由で nix fmt 等を実行)
├── taskfiles/              # Feature-scoped Taskfiles
├── install.cmd             # Windows one-command entrypoint
├── install.sh              # macOS/Linux one-command dispatcher
├── flake.nix               # Nix flake entry point
└── flake.lock
```

## セットアップフロー

| Platform    | Entrypoint     | System layer                             | User layer               | Runtime                        |
| ----------- | -------------- | ---------------------------------------- | ------------------------ | ------------------------------ |
| Windows     | `install.cmd`  | Winget + WSL 基盤（初回のみ）            | NixOS-WSL + Home Manager | Windows GUI + WSL2 / NixOS     |
| macOS ARM64 | `./install.sh` | nix-darwin                               | Home Manager             | Podman machine / native Hermes |
| Other Linux | `./install.sh` | none                                     | Home Manager             | rootless Podman                |
| NixOS       | `./install.sh` | NixOS generation + host hardware profile | Home Manager             | rootless Podman                |

Windows の通常セットアップは `install.cmd` から GUI/Winget と WSL/NixOS-WSL のフェーズを順に実行し、既存アプリを自動アンインストールしません。`-Phase Winget` を指定すると GUI アプリ導入だけを実行します。WSL 基盤が未導入なら UAC 昇格と Windows の再起動が必要になることがあり、再起動後に同じ入口を再実行します。distro の登録と NixOS/Home Manager の適用は元のユーザーで行います。Unix の Full support の共通フローは `preflight → Nix/bootstrap → task update → system switch → Home Manager → runtime acceptance` です。macOS では Podman machine と native Hermes の宣言済み構成を適用します。失敗時はその phase で停止し、同じ入口を再実行します。

非 NixOS Linux は `Nix/bootstrap → task update → Home Manager` の順に実行します。

通常の `./install.sh` は Nix を利用できる状態にしてから、毎回 `task update` を実行します。
Task がない環境では同じ更新スクリプトを直接実行します。`flake.lock` の更新と検査が成功した場合だけ
OS の rebuild または Home Manager の switch に進みます。[CI の固定入力](ci/README.md)は更新しません。
flake inputs だけを更新する場合は `task update` を使います。共通の updater が Dia の最新版を取得前に版付き URL へ解決し、Strata の feed も版付き URL で lock に保存します。通常更新は latest を追い、検証済みの lock は次回 release 後も再現できます。

## 役割分担

`nix/defaults.nix` は flake 出力を接続します。Home Manager 構成は `nix/home/configurations.nix`、OS 構成は `nix/hosts/configurations.nix` が組み立て、`platform` と CPU の `system` を選択します。
共通ユーザー設定は `nix/home/common.nix`、アプリの有効化と OS 差分は各 `nix/modules/` が所有します。
共通 OS 設定は `nix/hosts/default.nix`、OS ごとの設定は `nix/hosts/darwin/`・`linux/`・`wsl/` に分けます。
共通アプリ module は `nix/modules/default.nix`、アプリ内の子 module はその親、OS 固有の module は各 hosts の `imports` に明示します。統合環境と通常の Linux は同じ `nix/home/default.nix` を使います。
統合 Home Manager と standalone は同じ `nix/home/default.nix` を使います。
OS の nix.conf と GC は hosts、standalone のユーザー設定と GC は home が所有します。
Home Manager のユーザー名は `nix/home/settings.nix`、各 stateVersion は root の `flake.nix`、共有 Nix 設定は `nix/modules/nix/settings.nix` に宣言します。
Darwin は `system.primaryUser`、WSL は上書き可能な `wsl.defaultUser` を使い、統合 Home Manager は OS のユーザー名・ホーム・Nix package を標準継承します。
共通配列と Windows export は `nix/home/keybindings/`、アプリの導入・設定・サービス・生成関数は `nix/modules/` が所有します。
共通フォント package は NixOS / nix-darwin 統合時には system、standalone 時には Home Manager が供給します。

| 役割                    | ツール             | 説明                                                         |
| ----------------------- | ------------------ | ------------------------------------------------------------ |
| Unix CLI / GUI 定義     | Nix / Home Manager | アプリごとの module が導入・設定・連携・専用の実行依存を所有 |
| Unix ユーザーパッケージ | Home Manager       | macOS、NixOS、Ubuntu、Debian で共通の `home.packages`        |
| Windows パッケージ      | winget             | 独立した標準 manifest を winget import で適用                |
| macOS システム          | nix-darwin         | Nix 管理のアプリと Home Manager を適用                       |
| NixOS システム          | NixOS module       | native/WSL host、Podman、Home Manager を generation に統合   |
| Unix ユーザー設定       | Home Manager       | shell、Git、terminal、editor の設定を宣言                    |
| Windows 設定            | chezmoi            | Windows のユーザー設定のみを配布                             |

WSL の Git 設定は、ユーザー設定を Home Manager、共有 checkout の信頼設定を
NixOS `programs.git.config.safe.directory` が所有します。再構築 wrapper はローカルの
`--flake` から canonical path を求め、今回の checkout 一件だけを宣言に渡します。
system trust は全ユーザーに適用されるため、親ディレクトリ、wildcard、過去の checkout は追加しません。
installer は `~/.gitconfig` や XDG Git config を追記・コピーせず、mutable include も作りません。
初回 postinstall の更新・構築は明示的な `path:` provider、適用後は Git provider を使用します。
checkout を移動した場合も、新しい信頼設定の適用には明示的な初回 `path:` 構築が必要です。

コンテナは Home Manager の `services.podman` が管理し、macOS は標準の Podman machine、
Linux / WSL は rootless Podman とユーザー用 API ソケットを使います。
NixOS の互換コマンドと API unit は `nix/hosts/linux/default.nix` の標準 `virtualisation.podman` が管理します。
Home Manager の手書き API unit は standalone Linux だけに適用します。
Lazydocker と MCP Gateway の wrapper は Podman API の接続先を設定します。
Docker CLI package は導入せず、upstream が必要とする `docker` コマンドは Podman へのリンクで供給します。

macOS の遠隔試験には nix-darwin が配置する Tailscale Standalone 版と OpenSSH を使います。
初回の反映後は「Nix Apps」の Tailscale を開き、macOS の VPN 設定を許可してログインします。
管理画面で Muse の端末参加を承認し、Muse から Mac の TCP 22 への接続を許可します。
Muse は専用の `muse` ユーザーと公開鍵を使います。macOS のリモートログインが許可リストを使う場合は、
nix-darwin が反映時に `muse` を追加します。
試験用のファイルは専用ユーザーが読める場所に用意します。
macOS と WSL の `muse` アカウントは、`nix/modules/ssh/default.nix` の `dotfiles.ssh.muse.publicKey` を共有します。
鍵を交換するときは、この値を更新して両ホストの構成を反映します。秘密鍵は Muse の VM が保持します。

## Hermes Runtime and Bootstrap Ownership

macOS と Linux/WSL の Hermes は、固定した `hermes-agent` flake input の公式 Home
Manager module を使います。gateway は Linux/WSL の systemd、macOS の launchd が
native user service として管理します。Windows は指定した NixOS-WSL 内の同じ
CLI と service を使います。runtime state は root Hermes home（既定値 `~/.hermes`）
に保持します。

| 所有者        | 正本                                       | 責務                                                                              |
| ------------- | ------------------------------------------ | --------------------------------------------------------------------------------- |
| Hermes root   | `nix/modules/ai_agents/hermes/default.nix` | 公式 Home Manager module による導入、Desktop、gateway、root 設定、外部 LCM plugin |
| 共通 MCP      | `nix/modules/ai_agents/mcp/default.nix`    | Codex と root Hermes が共有する `MCP_DOCKER` / `chrome` / `xapi` / `pipedream`    |
| MCP package   | `nix/modules/ai_agents/mcp-packages.nix`   | `mcp-servers` の Chrome 既製 package と、`xurl` の upstream source を使う         |
| Named profile | 各 profile の Git source                   | `config.yaml` と個別 secret refs。公式 `hermes profile install` / `update` で反映 |
| 運用コマンド  | `taskfiles/hermes/taskfile.yml`            | gateway 操作、公式 profile 更新、lifelog の Git 同期、X API 認証                  |

Chrome と X API MCP は、独立した native Home Manager service `mcp-chrome` /
`mcp-xapi` が管理します。各 service は `mcp-proxy` で1つの persistent stdio child を
保持します。client は `mcp-chrome-client` / `mcp-xapi-client` stdio adapter から
内部の HTTP を owner-private な Unix socket で接続します。TCP port は開きません。
socket は `$XDG_STATE_HOME/mcp/{chrome,xapi}.sock`、0600の token は同じ directory の
`shared-token` に保持し、親 directory を0700にします。client と service は所有者と
置換できない祖先 directory を検証し、全 route を Bearer 認証と Host/Origin 検証で保護します。
Linux/WSL は systemd user service、macOS は launchd agent を使います。
Chrome は Nix 管理のブラウザを headless で起動し、display や WSLg は不要です。
root Hermes home の `.browser` は `mcp-chrome`、`.xurl` cache は `mcp-xapi` が保持します。
xurl の固定 path `~/.xurl` は Home Manager が既存 Hermes cache
へリンクし、既存実体との衝突では反映を
停止します。named profile は root の MCP 設定を継承しないため、各 Git source に
gateway 参照または対応する stdio adapter の定義が必要です。無認証の URL からは接続できません。
Pipedream の OAuth は client ごとに行います。

X API 認証 task は `mcp-xapi` を停止してから interactive OAuth を行い、token の
同期成功後に service を再起動します。これにより認証中の同時 cache 更新を避けます。

旧 Hermes Docker Agent / Dashboard、Browser/noVNC、X API sidecar の
Compose 設定、image、Docker 固有 adapter は削除済みです。既存 Docker volume、
browser profile、OAuth cache、secret、session、memory、log は自動移行・削除しません。
`MCP_DOCKER` は Podman 上で実行します。

Docker MCP Toolkit は Unix 側の `scripts/sh/mcp-toolkit.sh` が管理します。
`task mcp:toolkit:*` は Windows からも NixOS-WSL 内で実行し、Windows の Docker CLI は使いません。
MCP gateway の接続設定は Nix の `programs.mcp.servers` が所有し、リポジトリの `.mcp.json` には重複定義しません。
Docker 公式 gateway は `docker-mcp` input の固定した Git source と同梱依存からビルドし、
Home Manager が単体の `docker-mcp` コマンドを導入します。
`programs.mcp.servers.MCP_DOCKER.args` で Context7、Firecrawl、GitHub 公式、Playwright を指定します。
可変プロファイルへの同期処理は使いません。
`./install.sh` が Git source の lock を更新し、gateway と接続設定を反映します。
wrapper は `DOCKER_MCP_IN_CONTAINER=1` で Desktop 固有の検査を省き、Podman API を使います。
`DOCKER_CONFIG` は Home Manager が `${HOME}/.docker` と明示設定し、MCP クライアントにも渡します。
gateway と手動タスクは未設定・空の `DOCKER_CONFIG` をエラーにします。
`mcp:toolkit:secrets` は 1Password から `${DOCKER_CONFIG}/mcp/secrets.env` へ秘密情報を同期します。
ファイルは所有者だけが読み書きでき、全件の取得に成功してから置き換えます。gateway は `--secrets` で読み込みます。
`mcp:toolkit:status` は版を表示します。秘密情報と OAuth 認証は Nix store に含めません。

lifelog の正規 path は `${HERMES_HOME}/shared/lifelog` です。
`hermes:repository:sync` はこの既存 checkout の commit を native Git で pull/push
します。旧 `${HERMES_HOME}/core/lifelog` の自動移行や削除は行いません。

## Local MLflow service

`docker/local-ai-services/compose.yml` manages the pinned MLflow tracking server.
`task mlflow:up` starts it; `task mlflow:verify` checks its HTTP health endpoint.
Persistent state remains under `MLFLOW_DATA_DIR` (default: `~/.local/share/mlflow`).
The `local-ai-services` bridge network is independent of the native Hermes
runtime. No inference provider or model download is configured here.

## パッケージ管理フロー

```text
nix/modules/default.nix ── 共通アプリを明示的に import
├── 各アプリ module ───── enable に従う package 選択・設定・連携・専用の実行依存
└── editors/nvim/ ─────── Neovim・LSP・整形ツール・toolchain・プラグイン

nix/home/common.nix ── 共通ユーザー基盤設定
nix/hosts/<platform>/ ── OS 基盤設定
nix/defaults.nix ── flake 出力の組み立てと構成登録

chezmoi/winget/packages.json ── Windows GUI を直接宣言
```

### ツール追加手順

1. 各アプリの module が原則 enable = true を宣言し、package・設定・専用依存を所有する。Neovim の LSP・整形ツール・toolchain は Neovim module に置く。
2. アプリの `default.nix` と、必要な OS 用の `nixos.nix` / `darwin.nix` を明示 import する。module 内に OS 名のディレクトリは作らない。純粋な factory・renderer は通常の関数として使う。
3. Windows に追加する場合は `chezmoi/winget/packages.json` のWinGet 標準 import schema に合わせ、package ID・source・Scope を直接記述する。
4. 各 OS の通常インストーラーで反映する。具体的な入口と所有境界は [パッケージ管理](./nix/package-management.md) を参照する。

Windows 専用のアプリも同じ WinGet manifest に直接追加する。Unix の Nix module に Windows install metadata は置かない。

---

## Windows セットアップ

`install.cmd` と `task install` は同じ `install.ps1` を使います。
WinGet の標準 master を一度 import して Task も導入し、Taskfile の WSL → chezmoi へ進みます。
WSL 基盤が必要な場合だけ OS コマンドを昇格し、再起動要求で停止します。distro 登録は元のユーザーで行います。
新規導入と既存 distro は共通の setup に合流し、NixOS/Home Manager は lock 済みの依存を一度だけ反映します。

実装本体は `install.ps1` と、native 実行・WSL 登録と同期を担当する2ライブラリです。
クラス、結果オブジェクト、ハンドラー、独自 runner はありません。標準コマンドで済む処理をラッパーに分割しません。
CI は Windows Store の準備、安定した5.1からのruntime準備とログ、使い捨てWSL E2Eの3ファイルにまとめます。
詳細は [Windows セットアップ](./scripts/powershell/README.md) を参照してください。

## テスト戦略

検証は「静的契約 → build → 破壊的 convergence → runtime acceptance」の順で強くなります。

| Workflow         | Runner                     | Guarantee                                                                      |
| ---------------- | -------------------------- | ------------------------------------------------------------------------------ |
| `ci-nix.yml`     | hosted Linux/macOS/Windows | Nix lint・format・build・Windows manifest 検査と OS 別 installer / runtime E2E |
| `ci-chezmoi.yml` | hosted Windows             | chezmoi の Windows 管理対象と template BOM 検査                                |

通常 CI はこの2本に集約します。`codeql.yml` は独立した Actions セキュリティ検査として維持します。
選別ルールは `.github/actions/detect-ci-changes/action.yml` の Bash に直接定義し、外部 manifest と専用 Python detector は持ちません。
Git の差分を共有検査用の `nix`・`chezmoi`・`other` と、構成適用用の `linux`・`darwin`・`wsl`・`windows` に分類し、workflow の `if` で実行条件を定義します。
Nix 設定は Nix、Windows の chezmoi 設定は chezmoi、共通 installer・scripts・Taskfile・Docker・workflow・テストは全分類を選択します。
共有キー設定、flake input、Windows manifest は Nix と chezmoi を両方選択します。
通常の docs / README / AGENTS はスキップしますが、配布対象の agent 設定などの Markdown はその所属分類で検証します。
分類は排他的ではなく、複数変更の和集合を実行します。Windows manifest の変更は共有 checks と Windows installer、OS 固有 host の変更は該当 OS の build / E2E を選択します。
共有 Nix module や flake input、共通スクリプトは依存する各 OS を選択し、配布するキーバインド help 文書も実行対象に含めます。

Changes ジョブは各 workflow に一つだけ置きます。workflow は常時起動し、対象外の
検証ジョブだけを `if` でスキップします。検出失敗はチェック失敗、手動実行は全分類を対象とします。
PR は merge-base から削除・移動元も含めた差分を NUL 区切りで扱い、push のゼロ base SHA は
empty tree と比較します。各工程の対象はイベントで受け取った source SHA に固定します。

CI の依存ツールは `flake.lock` に従う薄い `.#ci` 環境へ集約し、Linux は native hosted runner 上で Nix を実行します。
全 platform の CI 手順は `taskfiles/ci/taskfile.yml` の `ci:build` / `ci:e2e` にそろえます。
producer は入力と checks を検証してから対象の成果物を一度構築し、別の consumer に渡します。
consumer は対象 SHA・platform・digest を検証し、本番 installer の反映 → 再起動または新しい
セッション → runtime assertion を実行します。Bash / PowerShell adapter は OS の操作だけを担当し、
工程順序を workflow と script に重複定義しません。

Linux producer は通常の checks をすべて実行し、変更分類で選択された
standalone Home Manager、WSL、本番設定を取り込む NixOS VM driver を同じ store で構築します。
native Linux が選択された場合は VM の runtime check も必須です。Linux の E2E は VM 内の本番 `install.sh` と reboot 後の CLI・service・
healthを確認します。macOS の E2E も producer の構成を本番 `install.sh` で反映し、
service の再起動と新しい login shell で確認します。Windows は配布コードと WinGet master の
plan を作り、PowerShell 5.1 / 7 それぞれで WinGet → WSL setup → chezmoi の本番経路を実行します。
WSL は cold restart 後の system path・service・health、Windows は新しい profile session と
導入済み package / 設定を確認します。WinGet / Store が実際に解決した版は inventory に記録します。

必須 artifact は producer の artifact ID、source SHA と root store paths を持ち、任意の
GitHub Actions cache と分離します。E2E 内では input を更新せず、欠落した成果物をソースビルドで
補いません。source SHA が異なる実行には、その SHA で得た検証結果を使います。
optional cache は収まる依存出力を部分保存して高速化するためのもので、E2E の成功条件ではありません。
PR のビルド失敗時も完了済み出力を PR の範囲内で保存し、再試行で利用します。main の共有 cache は成功時だけ保存します。
詳細は [CI の実行環境とキャッシュ](./ci/README.md#nix-成果物の再利用) を参照してください。

GitHub-hosted macOS / Windows の host OS reboot は対象外です。service / shell session の
再起動と、NixOS VM / WSL の実際の reboot を区別します。非 NixOS Linux の standalone Home Manager は
build と installer contract の対象であり、Ubuntu / Debian の activation runtime を確認したとは扱いません。
`ci-nix.yml` の `complete` は、必要な build / E2E の success と対象外ジョブの skipped を確認します。

---

## 関連ドキュメント

- [パッケージ管理](./nix/package-management.md)
- [chezmoi ドキュメント](./chezmoi/)
- [フォーマッター設定](./formatter/)
- [Windows セットアップ](./scripts/powershell/README.md)
- [Hermes bootstrap operations](./hermes-agent/bootstrap.md)

# デスクトップキー設定の所有範囲

共通キー配列は `nix/home/keybindings/`、アプリの設定・サービスは `nix/modules/`、OS 別選択は `nix/hosts/default.nix` が所有します。macOS は AeroSpace、native NixOS は Hyprland を使います。NixOS-WSL には compositor を導入しません。

Windows では `WslSuperKey` がアプリ起動用の Win ショートカットを処理します。Windows Terminal の WSL ペインでは、ほかの Win キー入力を Super 修飾付きの端末入力へ変換します。Ghostty と Herdr のキーは Home Manager が管理します。

共通配列の `Super` は macOS では `Command`、WSL では Windows キーを指します。Windows Terminal の設定だけでは、Windows が先に処理する予約キーを上書きできません。`Win+Space` は通常、入力言語・配列の切り替えに使われます（[Windows Terminal の制約](https://learn.microsoft.com/en-us/windows/terminal/customize-settings/key-bindings)、[Windows のショートカット](https://support.microsoft.com/en-us/accessibility/windows/keyboard-shortcuts-in-windows)）。

Herdr は Omarchy と同じ `Ctrl+Space` を prefix として使います。`Win+Space` は `ESC[32;9u` として転送し、Ctrl+Space へは置き換えません。受信アプリが Super を解釈する必要があります。

転送対象は通常権限の Windows Terminal で、`Microsoft.WSL` プロファイルの端末にフォーカスがある場合です。プロファイルの `tabTitle` を `[dotfiles:WSL]`、`suppressApplicationTitle` を true にして対象を識別します。検索欄、設定画面、他のプロファイル、管理者の端末は対象外です。対応するキーは英数字・記号・Space・Enter・Tab・Esc・Backspace・矢印・Home/End・Insert/Delete・PageUp/PageDownです。追加の Shift/Ctrl/Alt も転送します。未対応キーは無修飾の入力に化けないよう消費します。WSLg の GUI アプリへの生のキー転送、セキュアデスクトップや Win+L の抑止は保証しません。

chezmoi が .NET Framework のコンパイラーで adapter を生成し、HKCU Run にユーザーのログイン時起動を登録します。再適用は既存の adapter を停止して置き換え、他アプリの Run 値を保持します。停止は `%LOCALAPPDATA%\dotfiles\WslSuperKey.exe --stop`、再開は同じ exe の起動です。PowerToys は不要です。実機の専用 Windows Terminal→WSL で合成 Win+Space の受信バイトを確認済みですが、物理キーの動作は未確認です。

Omarchy 配列の直接ショートカットには Windows Terminal の標準キーと重なるものもあります。`Alt+矢印` などの転送はホスト端末側の設定に依存し、Herdr の設定検証だけで実キー入力の動作確認とはしません。

## ターミナルの境界

Windows Terminal の設定は chezmoi が管理します。PowerShell 7 を既定プロファイルとし、NixOS-WSL は Windows Terminal が自動生成する `NixOS` プロファイルから起動します。Ghostty と Herdr の Unix 設定は Home Manager が管理します。

Nix のテストは純粋な設定生成と実効値を検査します。実機の compositor 動作やキー入力は対象 host 上で確認します。

キー配置は OS をまたぐ個人設定であり、特定 host や package の配布定義には属しません。一方、セッションやサービスの有効化は OS 側の責務です。この変更理由の違いで分割し、新しいトップレベルのディレクトリを増やさず既存の home/hosts 境界を使います。SSOT は各定義を一度だけ持つことであり、1 ファイルへの集約ではありません。Unix module と Windows manifest の共通ルールは [パッケージ管理の分割理由](../nix/package-management.md#分割の理由と編集先) を参照してください。

## 読み込みと設定の所有者

- `nix/modules/aerospace/default.nix` は `aerospace.nix` を通常の Nix `import` で呼び、生成結果を `programs.aerospace.settings.mode.main.binding` に渡します。設定ファイルと launchd は Home Manager が所有します。
- native NixOS は `nix/hosts/linux/default.nix` がセッションと Home Manager を接続します。`nix/modules/hyprland/default.nix` が `configType = "lua"` を明示し、ユーザー設定を配置します。architecture は `system` 引数で選択します。
- native NixOS と standalone Linux は同じ `nix/home/default.nix` を使い、Hyprland の system 設定は native 構成だけが有効化します。
- 共通データと純粋な設定生成関数は Home Manager module ではありません。これらを module の `imports` に渡しません。

## 対象範囲と実装状況

| 環境                          | デスクトップ層   | Super              | 有効化の境界                                                      |
| ----------------------------- | ---------------- | ------------------ | ----------------------------------------------------------------- |
| macOS                         | AeroSpace        | Command            | Home Manager のユーザーサービス。Accessibility は実機で許可が必要 |
| native NixOS                  | Hyprland         | Super/Windows キー | native Linux host のみで有効化。実機検証は未実施                  |
| Windows                       | 標準デスクトップ | Windows キー       | `WslSuperKey` が Windows 全体で NixOS-WSL のアプリ起動キーを処理  |
| NixOS-WSL                     | host が担当      | Windows キー       | guest に compositor を導入せず、Windows host の構成に従う         |
| standalone Linux Home Manager | 自動導入なし     | —                  | 共通 CLI module では desktop session を変更しない                 |

Unix GUI の導入・設定はアプリごとの Home Manager module が所有し、実アプリ module は imports に明示し、共通・OS 別構成の型付き option で有効化します。Windows GUI の導入は `chezmoi/winget/packages.json` が所有します。Hyprland のユーザー設定は `nix/modules/hyprland/default.nix` が管理します。Hyprland のセッションは `nix/home/` / `nix/hosts/` の native Linux 設定で有効化します。standalone / WSL には compositor を自動導入しません。

native NixOS では window/workspace 操作と terminal/browser/files/notes/AI/passwords/launcher/help/activity の起動を生成します。capture、calculator、lock、clipboard、emoji、audio、bluetooth、display、network、power、passthrough は未対応です。対応する実装なしにキーを割り当てないため、macOS と完全同等ではありません。既存の display manager は変更せず、Hyprland セッションを選択するか TTY から `Hyprland` を起動します。

native NixOS では `Super+Shift+G` で Beeper を起動します。

native NixOS の AI キーは公式 Linux 版の `chatgpt` アプリを起動します。アプリと同梱 Codex CLI は Home Manager が導入し、WSL には Linux GUI を配布しません。

主な共通操作は Super+Enter のターミナル起動、Super+矢印のウィンドウ移動、Super+数字の workspace 切り替え、Super+Shift+数字の移動、Super+Tab の次 workspace、Super+F の全画面、Super+T の floating 切り替えです。OS の機能が異なる場合、renderer は対応できる action のみ生成し、未対応 action を `unsupported` として公開します。共通定義にあることだけで、その OS で動作するとはみなしません。

macOS の全キー、標準 shortcut への影響、初回権限設定と回復方法は [macOS の運用](./omarchy-macos.md) を参照してください。AeroSpace の scratchpad は専用 workspace、group は accordion で代替します。Hyprland と挙動が同じになる保証はありません。

## Windows デスクトップの運用

`Win+Shift+G` で WSL の Beeper、`Win+Shift+O` で Obsidian、`Win+Shift+B` で Chrome、`Win+Shift+F` で Files を起動します。対応するキーは共通定義から生成する [WSL アプリの一覧](../../chezmoi/keybindings/wsl-apps.json) にあります。アプリ起動キーに割り当てた組み合わせは、Windows の既定の操作より優先されます。

## 反映手順

NixOS-WSL の Neovim・Ghostty・Herdr の設定は `./install.sh` で反映し、アプリを再起動します。共通キーは Nix から直接生成するため、Windows 側の export や chezmoi は不要です。

Windows のアプリ起動キー、テーマ、フォントを変更したら、次のコマンドで適用します。

```powershell
task keybindings:export
task chezmoi
```

`task keybindings:export` は Windows 向けの外観とアプリ起動キーを更新します。Windows では WSL の Nix を使って生成します。chezmoi は生成済みの設定を読み込み、GitHub Actions は Nix 定義との一致を検査します。

通常の `install.cmd` は Windows GUI アプリの導入、NixOS-WSL の準備・同期、`./install.sh`、Windows chezmoi の順に実行します。`./install.sh` が WSL のアプリ設定を、chezmoi が Windows のユーザー設定を反映します。

## ターミナルとの境界と検証

デスクトップ配列は各 OS の desktop adapter が扱います。Windows Terminal は標準ショートカットを使います。Unix では Ghostty をホスト端末とし、タブ・ペイン・セッションは Herdr の `Ctrl+Space` prefix で操作します。Ghostty の split / tab 操作キーは割り当てません。配列は [キーバインド統一方針](./keybindings.md) を参照してください。

Nix の検証では共通キーの重複、renderer の出力、host import の境界を確認します。実機では対象セッションで端末起動、方向移動、workspace 切り替えと移動、floating、全画面をキー入力で確認します。Nix 評価や設定生成の成功だけでは compositor の起動、macOS の Accessibilityは確認できません。

`nix build .#checks.aarch64-darwin.aerospace-workspace-cycle` は生成した巡回スクリプトを実行し、1〜10 の順序、scratchpad の除外、CLI エラーの伝播を検証します。これは CLI 境界の検証であり、macOS の実キー入力テストを置き換えません。

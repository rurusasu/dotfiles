# Chezmoi の使い方

## Windows での初回適用

リポジトリのルートで実行します。chezmoi 自体は Windows installer が WinGet で導入します。

```powershell
chezmoi init --source "$PWD/chezmoi"
task chezmoi
```

`task chezmoi` は既定のターミナル、Windows Terminal の設定、PowerShell プロファイルを適用します。NixOS-WSL では実行しません。

## 更新

```powershell
task chezmoi
```

差分を確認する場合:

```powershell
chezmoi --source "$PWD/chezmoi" diff
```

## 配置先とプロファイル

WinGet が `Microsoft.IntelligentTerminal` を導入し、chezmoi が現在の Windows ユーザーの既定のターミナルに設定します。既存環境に追加する場合は `install.cmd -Phase Winget` を先に実行します。

chezmoi は `%LOCALAPPDATA%/Packages/Microsoft.WindowsTerminal_8wekyb3d8bbwe/LocalState/settings.json` と `%USERPROFILE%/Documents/PowerShell/Microsoft.PowerShell_profile.ps1` も管理します。Windows Terminal の既定プロファイルは PowerShell 7 です。NixOS-WSL は Windows Terminal が自動生成する `NixOS` プロファイルから起動します。

PowerShell から NixOS のタブを開く場合は `wt.exe -p NixOS`、現在のタブで NixOS に入る場合は `wsl.exe -d NixOS` を使います。

Windows Terminal のフォントは UDEV Gothic NF の 10 pt、配色は Catppuccin Mocha、不透明度は 75% です。タブ・ペインの操作は標準ショートカットを使います。

`modify_settings.json` は既存の JSONC 設定を読み、既定プロファイル・フォント・配色・不透明度をマージします。配色は `%LOCALAPPDATA%/Microsoft/Windows Terminal/Fragments/dotfiles/theme.json` の fragment で追加します。

PowerShell 7 は、対話コンソールで PSReadLine が `PredictionViewStyle` オプションを提供している場合、`ListView` で履歴の候補を入力中に表示し、文字を追加すると候補を絞り込みます。未実行のコマンドやサブコマンドは通常の Tab 補完で選びます。WSL の有無に依存しません。適用後は PowerShell の新しいタブを開くか、`. $PROFILE` で再読み込みします。

macOS、Linux、NixOS-WSL 内部の Ghostty / Herdr 設定は Home Manager が管理し、Windows 用 chezmoi source からは配布しません。テーマ・フォントの正本を変更した場合は `task keybindings:export` で共通の `chezmoi/appearance/appearance.json` を更新してから chezmoi を適用します。

## Windows の共通エイリアス

Windows のエイリアスと関数も chezmoi の PowerShell profile が管理します。WSL の Zsh と同じ名前・オプションで Windows の実行ファイルを呼び出します。

| コマンド                   | Windows 側の動作                |
| -------------------------- | ------------------------------- |
| `eza`                      | アイコン・自動色・tree 表示     |
| `ls`                       | 深さ 1 の eza 表示              |
| `ll` / `la` / `lt` / `lla` | Zsh と同じ eza の表示オプション |
| `cat ファイル`             | `bat.exe` で構文を色分け        |
| `grep` / `find`            | `rg.exe` / `fd.exe`             |
| `lg`                       | `lazygit.exe`                   |

`cat README.md` は、Markdown とコードブロックを色分けして表示します。`cat -Raw README.md` やパイプラインでは `Get-Content` を使います。

`eza`・`bat`・`fd`・`ripgrep`・`lazygit` の導入情報は `chezmoi/winget/packages.json` が管理します。Windows のアプリ設定・短縮コマンドはこの manifest に載っているアプリだけを対象とします。`install.cmd -Phase Winget` で導入し、`task chezmoi` と `. $PROFILE` で profile を反映します。Unix 側の Nix 設定は、その checkout で `./install.sh` を実行して反映します。

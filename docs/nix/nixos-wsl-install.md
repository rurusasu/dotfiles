# NixOS-WSL インストールと初期 setup

Windows の通常入口は `task install` です。GUI アプリ導入、lock 済みの NixOS-WSL の反映、
Windows chezmoi の適用を順に実行します。Nix の反映は WSL phase で一度だけ行います。
既存 distro は再利用し、未登録なら公式の `nixos.wsl` を取得して登録します。
登録には `wsl --install --from-file` を使い、失敗時は停止します。
`scripts/powershell/lib/Invoke-NixosWslSetup.ps1` が checkout を同期して NixOS/Home Manager を適用します。
初回登録時は Windows 標準の `curl.exe` で最新リリースの `nixos.wsl` を直接ダウンロードします。
`ReleaseTag` を指定した場合だけ GitHub API でリリース情報を取得し、対象ファイルの有無を確認します。
一時的な HTTP エラーは15秒間隔で最大5回再試行し、取得失敗時は登録せず一時ファイルを削除します。

## 推奨: Windows installer から実行する

checkout のルートで通常ユーザーの PowerShell から実行します。

```powershell
task install
```

`install.cmd` は先に PowerShell で WinGet master を適用し、Task もそこから導入します。Task の事前導入は不要です。同期オプションを指定する場合も同じ入口を使います。

```powershell
.\install.cmd
# GUI アプリだけを導入・更新
.\install.cmd -Phase Winget
# 既存 WSL checkout を使用し、逆同期を行わない
.\install.cmd -DistroName NixOS -SyncMode none -SyncBack none
```

実行順序は `taskfiles/install/taskfile.yml` の `install` が管理します。
`install.cmd` / `install.ps1` は WinGet master 適用後に `task install INSTALL_STAGE=apply` を一度呼びます。Taskfile は WSL と chezmoi の後続処理だけを実行するため、WinGet は再実行しません。master 適用に失敗した場合、または適用後も Task が見つからない場合は停止します。
WSL 基盤の有効化だけ UAC 昇格し、
成功後は再起動して `install.cmd` を再実行するよう案内します。distro の登録と設定適用は元のユーザーで行います。
再起動待ちは WSL phase が終了コード `3010` で停止し、chezmoi へ進まず、`Setup Complete!` も表示しません。状態ファイルは作りません。
直接の `task install` は Task 標準の終了コード `201`、`task --exit-code install` は `194`（Task が `3010` を8ビットへ変換した値）を返します。
起動補助の `install.cmd` / `install.ps1` は、この値を Windows 標準の `3010` に戻して返します。再起動後は同じインストールコマンドを再実行します。
初回導入で設定適用を二重実行しません。失敗時は非ゼロ終了し、`Setup Complete!` は表示しません。

`-DistroName`、`-InstallDir`、`-ReleaseTag`、`-SyncMode`、`-SyncBack`、
`-ForcePostInstall` を指定できます。`system.stateVersion` は
`nix/hosts/linux/default.nix` の `system.stateVersion` を使います。
同期オプションと既存環境のバックアップについては後述を参照してください。
以下は distro の手動導入と、設定適用だけを独立して実行する場合の手順です。

## 前提

- Windows 10 version 2004 (build 19041) 以降、または Windows 11
- WSL 2（手動の `--from-file` 手順に対応しているかは `wsl --help` で確認）
- 管理者権限の PowerShell（WSL 基盤を初めて有効化するときだけ）
- Git

公式資料: [NixOS-WSL Installation](https://nix-community.github.io/NixOS-WSL/install.html)、
[Microsoft: Install WSL](https://learn.microsoft.com/en-us/windows/wsl/install)。

## 1. WSL 基盤と公式ディストリビューションを準備する

管理者 PowerShell で、WSL 未導入の場合だけ実行します。

```powershell
wsl --install --no-distribution
```

再起動を求められた場合は再起動してください。既存の WSL が動作していれば省略できます。
`wsl --version` が成功していても、`VirtualMachinePlatform` が無効だと WSL 2 は起動できません。
installer はこの状態を検出して、WSL 基盤の有効化と再起動を案内します。
WSL を更新・確認する場合は次を実行します。

```powershell
wsl --update
wsl --version
wsl --status
```

[公式 release](https://github.com/nix-community/NixOS-WSL/releases/latest) から `nixos.wsl` をダウンロードし、
通常ユーザーの PowerShell で実行します。パスは実際の保存先に置き換えてください。

```powershell
wsl --install --from-file "$env:USERPROFILE\Downloads\nixos.wsl"
wsl -d NixOS
```

既定の登録名は `NixOS` です。既存の `NixOS` がある場合は再インストールせず使用してください。
登録名・保存先の変更や旧 WSL の手動 import は公式資料と `wsl --help` を参照してください。
以下の setup は release のダウンロードやディストリビューションの登録を行いません。

初回は NixOS-WSL の案内に従って通常ユーザーのパスワードを設定します。

```bash
passwd
exit
```

## 2. Windows checkout から WSL setup を明示的に実行する

Windows 側に checkout がなければ clone し、通常ユーザーの新しい PowerShell をそのルートで開きます。
既存 checkout は再利用してください。次の呼び出しは WSL 内の構成を変更するため、
既存環境では先に VHD と stateful data をバックアップしてください。

```powershell
git clone https://github.com/rurusasu/dotfiles.git
cd dotfiles

. ./scripts/powershell/lib/Invoke-ExternalCommand.ps1
. ./scripts/powershell/lib/Invoke-NixosWslSetup.ps1
Invoke-NixosWslSetup -Repository (Get-Location).Path -DistroName NixOS -SyncMode link -SyncBack lock
```

NixOS の stateVersion は共通 entrypoint が設定し、追加引数の指定は不要です。

設定適用だけを独立して呼び出すこともできます。

```text
公式 nixos.wsl を手動導入
  -> Invoke-NixosWslSetup -Repository <Windows checkout> -DistroName NixOS
  -> checkout 同期（公式既定ユーザー nixos）
  -> nixos-rebuild switch --flake path:<checkout>#nixos --impure --no-update-lock-file
```

初期 NixOS-WSL イメージには Git CLI がないため、ローカル checkout は明示的な `path:` flake として扱います。
通常のファイルシステムパスを渡すと Git flake として自動判定され、Git CLI が必要になるためです。

[公式手順](https://nix-community.github.io/NixOS-WSL/install.html)の標準アカウントは `nixos` です。セットアップは flake の `wsl.defaultUser` を読み取り、WSL の現在の既定ユーザーと一致することを確認します。設定済みのカスタムユーザーも利用できます。`nix/hosts/default.nix` は
`wsl.defaultUser` を使って Home Manager を接続し、アカウント名と UID の既定値は NixOS-WSL module に任せます。
ユーザー名・UID/GID・checkout を独自 JSON に保存する処理はありません。

## 同期オプション

`Invoke-NixosWslSetup` の名前付き引数で指定します。

| Option             | 値と意味                                                                                                                                   |
| ------------------ | ------------------------------------------------------------------------------------------------------------------------------------------ |
| `SyncMode`         | `link`（既定）: Windows checkout への symlink、`repo`: 完全コピー、`nix`: 既存 checkout の nix/ だけ同期、`none`: 既存 WSL checkout を使用 |
| `SyncBack`         | `lock`（既定）: flake.lock だけ戻す、`none`: 戻さない、`repo`: checkout を戻す                                                             |
| `ForcePostInstall` | 既存 checkout が競合した場合、隣接する `.backup-<ID>` へ移動して同期を許可                                                                 |
| `TimeoutSeconds`   | 各 WSL setup コマンドのタイムアウト（既定 1800 秒）                                                                                        |

`link` は Windows 側の変更が即時に見えます。既に同じ場所へのリンクなら維持します。
`repo` / `nix` と逆同期はファイルを上書きし得るため、両側の checkout をバックアップしてください。
`nix` は既に flake.nix・flake.lock・scripts/ を持つ完全な WSL checkout が必要で、
`SyncBack = 'repo'` と併用できません。
`ForcePostInstall` は通常設定せず、競合する checkout を退避する必要がある場合だけ明示します。
通常の setup と `./install.sh` は `--no-update-lock-file` で lock の変更を禁止します。
不足・不整合な lock は反映前に失敗します。依存の更新は WSL 内で `task update` を実行し、
更新した lock を commit / PR に含めて CI を通してから適用します。
WSL CI と通常の setup は同じ固定入力の方針で一度だけ反映します。

## 通常の反映

setup 済みの WSL では次を実行します。

```bash
~/.dotfiles/install.sh
```

WSL の OS 設定は `nix/hosts/wsl/default.nix`、ユーザー設定は `nix/home/wsl.nix`、アプリ設定は `nix/modules/` に置きます。
WSL のユーザーは `wsl.defaultUser`、ホームは `users.users.<name>.home` から取得し、
WSL のユーザー名は `nix/hosts/wsl/default.nix`、OS の stateVersion は `nix/hosts/linux/default.nix` で管理します。
architecture は構成の `system` 引数で指定し、CPU 別ディレクトリは設けません。
native NixOS 用の `/etc/nixos/hardware-configuration.nix` は WSL では通常不要です。

## Tailscale に参加する

NixOS-WSL は反映時に `tailscaled` を起動します。初回は `sudo tailscale up` が表示する URL を開き、接続元の Mac と同じ tailnet にログインします。参加後の状態と IP アドレスは `tailscale status` と `tailscale ip` で確認できます。

Muse の VM からは、tailnet 上の WSL の TCP 22 に `muse` で接続します。
`dotfiles.ssh.muse.publicKey` に対応する鍵を使います。Muse の SSH セッションでは PTY と転送が無効です。
Muse が読み書きできる範囲は WSL のファイル権限に従います。`/mnt` 配下の Windows ドライブにも適用されます。

## Mac から SSH で Herdr に接続する

Tailscale に参加した WSL へは、Mac から WSL の Tailscale IP または MagicDNS 名で直接接続します。Tailscale SSH は無効のまま、通常の OpenSSH と Mac の 1Password SSH agent で公開鍵認証します。

```bash
herdr --remote ssh://nixos@nixos.tail23c0aa.ts.net
```

接続先の名前とユーザー名は実環境に合わせます。この経路では以下の Windows のポート転送は不要です。接続先の 1Password agent は、WSL から GitHub などへ接続する際に使います。Mac からの接続を受けるために起動する必要はありません。

WSL host は OpenSSH サーバーを有効にし、`wsl.defaultUser` に対して公開鍵認証だけを許可します。
許可する公開鍵は、そのユーザーの Home Manager の `dotfiles.onePassword.ssh.publicKey` です。
Mac の 1Password SSH agent に対応する秘密鍵が必要です。WSL 側へ秘密鍵をコピーする必要はありません。
有効にするのは接続を受ける `sshd` です。OpenSSH の `ssh-agent` は引き続き無効とし、
SSH クライアントの認証には 1Password SSH agent を使います。
設定変更後は WSL で `./install.sh` を実行します。

標準の NAT ネットワークでは、Windows の TCP 2222 を WSL の TCP 22 に転送します。
`install.cmd` は WSL 反映後、`install:ssh` task で転送と firewall rule を適用します。
設定が変わる場合だけ Windows の UAC を表示し、ネットワーク設定部分を昇格します。
WSL の照会・登録・Nix 反映は元のユーザーで実行します。UAC を拒否した場合は成功扱いにしません。

転送設定だけを更新する場合は、Windows から次を実行します。

```powershell
.\install.cmd -Phase WslSsh
# または
task install:ssh
```

firewall rule は全ネットワークプロファイルで TCP 2222 の LocalSubnet だけを許可します。
Windows が Public の接続でも同じ LAN から SSH 接続でき、ネットワーク種別を変更する必要はありません。
SSH は WSL の公開鍵認証で保護します。LAN 外へ公開するルーターの転送は設定しません。
WSL 再起動で内部 IP が変わった場合も、同じ更新コマンドで転送先を更新できます。
既に正しい転送・firewall 設定なら再昇格しません。
NAT と転送の詳細は [Microsoft の WSL networking](https://learn.microsoft.com/en-us/windows/wsl/networking#accessing-a-wsl-2-distribution-from-your-local-area-network-lan) を参照してください。

Mac のターミナルから、`WINDOWS_LAN_IP` を Windows の LAN IP に置き換え、WSL のユーザー名を指定します。

```bash
ssh -t -p 2222 nixos@WINDOWS_LAN_IP 'herdr'
```

既存の既定セッションに接続するため、WSL 上で動作しているペインとエージェントを操作できます。
この構成の detach は `Ctrl+Space`、続いて `d` です。SSH 切断後も WSL が動いている間はペインが残ります。
Mac にも Herdr がある場合は `herdr --remote ssh://nixos@WINDOWS_LAN_IP:2222` でも接続できます。
詳細は [Herdr のリモート接続](https://herdr.dev/docs/persistence-remote/) を参照してください。

## WSLg のフォント

管理するアプリの既定フォントは `UDEV Gothic NF` に統一します。フォントの選択・導入は Nix、Windows の配置・登録は chezmoi が担当します。不足グリフ用には color emoji を残します。Windows 自体のシステム UI フォントや、Web サイトが CSS で指定したフォントは強制変更しません。

`nix/hosts/wsl/default.nix` の WSL 設定は WSLg server が読める通常ファイルとして UDEV の Regular / Bold と color emoji を配置します。WSLg 用 fontconfig の正本は `nix/modules/fonts/wsl-fontconfig.conf` です。server 標準の `/etc/fonts/fonts.conf` を読み込んだ後、解決された `sans-serif` に UDEV を優先指定し、Pango の titlebar にも適用します。

chezmoi はこの XML を `%USERPROFILE%/.config/dotfiles/wslg-fontconfig.conf` に配置し、`%USERPROFILE%/.wslgconfig` の `FONTCONFIG_FILE` を Windows home の `/mnt/<drive>/...` パスへ向けます。XML の参照先を Windows 側に置くことで、特定の user distro 内の設定や起動順に依存させません。フォント方針を chezmoi 側へ重複定義しません。

GTK の画面内フォントは `nix/modules/fonts/default.nix` が GTK 3 / 4 と設定ポータルへ配布します。WSL host は `programs.dconf.enable` で永続設定に必要な service を登録します。

反映は WSL で `./install.sh`、Windows で `task chezmoi` の順です。WSLg の新しい環境変数と titlebar font cache は、次の WSLg 再起動時に読み込まれます。作業を保存して Linux GUI アプリを閉じた後、Windows で `wsl --shutdown` を実行し、通常どおりアプリを起動してください。2026-10-14 に再起動後の通常 Chrome titlebar と Nautilus の UDEV・日本語表示を実機確認しました。

## WSLg の GPU 描画

WSL host は `wsl.useWindowsDriver = true` で Windows の D3D12 / DXCore ライブラリを
`/run/opengl-driver/lib` に接続します。`LD_LIBRARY_PATH` にそのディレクトリを設定し、
`GALLIUM_DRIVER=d3d12` で Mesa の描画経路を選択します。
Ghostty などの OpenGL アプリが CPU 描画の `llvmpipe` にフォールバックするのを防ぎます。
`nix/hosts/wsl/` の OS・ユーザー設定 が Windows driver・ポータル・ユーザーの描画環境を管理します。
シェルには `home.sessionVariables`、systemd 経由の GUI 起動には `systemd.user.sessionVariables` で渡します。
詳細は [NixOS-WSL の option](https://nix-community.github.io/NixOS-WSL/options.html#wsl.useWindowsDriver) と
[WSLg の D3D12 自動選択の問題](https://github.com/microsoft/wslg/issues/1332) を参照してください。

反映後は新しい WSL シェルで確認します。既に起動している Ghostty は再起動してください。

```bash
nix shell --inputs-from ~/.dotfiles nixpkgs#mesa-demos -c glxinfo -B
```

`OpenGL renderer string` が `D3D12 (<GPU 名>)`、`Accelerated` が `yes` なら GPU 描画です。
`direct rendering: Yes` や OpenGL のバージョンだけでは、GPU 描画かどうかは判別できません。
Wayland 側は同じ package の `eglinfo -B` で確認できます。

Windows 側には GPU メーカーの対応ドライバーが必要です。NixOS 内に native Linux 用の
NVIDIA カーネルドライバーを導入する構成ではありません。

## WSLg のデスクトップポータル

WSLg にはデスクトップセッションマネージャーがないため、`nixos-activation.service` の依存で
標準の `graphical-session.target` を起動し、ポータルを利用可能にします。
GTK backend が画面に接続できるよう、`DISPLAY=:0` と `WAYLAND_DISPLAY=wayland-0` を
systemd の `environment.d` にも渡します。通常のシェルの表示環境は WSLg が設定します。

反映後は次のコマンドで、サービス名だけでなく実際の設定取得を確認できます。

```bash
systemctl --user is-active graphical-session.target
busctl --user call org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop \
  org.freedesktop.portal.Settings Read ss org.freedesktop.appearance color-scheme
```

Ghostty 1.3.1 の起動ログには、設定で解決する警告と upstream 由来の警告があります。

| ログ                                                   | 原因と対応                                                                                                                                    |
| ------------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------------------------- |
| Portal の `startup job failed`                         | セッション target と GTK backend の環境が必要です。上記の設定と D-Bus 呼び出しで確認します。                                                  |
| `gtk-xft-dpi ... (-1)`                                 | GTK が DPI 設定を得られない場合に既定倍率を使います。Portal 起動後に解消することを実機で確認しました。                                        |
| Mesa の `fd -1` / device information                   | Mesa の Linux DRM 情報取得が WSL の D3D12 経路では失敗します。これだけで CPU 描画とは判断せず、上記の renderer を確認します。                 |
| `unimplemented action=.cell_size`                      | Ghostty 1.3.1 の GTK frontend が内部のセル寸法通知を実装していない警告です。設定のキー割り当てではありません。                                |
| Adwaita の `style-dark.css` などの deprecated resource | Ghostty に同梱された旧形式のテーマ resource に対する libadwaita の警告です。ユーザーのテーマ設定エラーではありません。                        |
| `水 ... discarding ic_width metric`                    | フォントの実グリフ幅が advance を超えたため、Ghostty がフォントサイズ正規化用の測定値を破棄しています。文字自体を削除する動作ではありません。 |

上記の実装は [Ghostty 1.3.1 の GTK frontend](https://github.com/ghostty-org/ghostty/blob/v1.3.1/src/apprt/gtk/class/application.zig)、
[DPI 処理](https://github.com/ghostty-org/ghostty/blob/v1.3.1/src/apprt/gtk/class/surface.zig)、
[フォント測定](https://github.com/ghostty-org/ghostty/blob/v1.3.1/src/font/face/freetype.zig)、
[Mesa 26.2.4 の loader](https://gitlab.freedesktop.org/mesa/mesa/-/blob/mesa-26.2.4/src/loader/loader.c)
で確認できます。WSL で `EGL_PLATFORM=surfaceless` も試しましたが Mesa の警告は残り、
`MESA_LOADER_DRIVER_OVERRIDE=d3d12` は別の EGL 警告を生んだため、いずれも常設しません。

## system version と system.stateVersion

`system.stateVersion` は永続データの形式やサービスの既定値に使う設定値です。
ユーザーは `wsl.defaultUser` で上書きでき、既定ユーザーは `nix/hosts/wsl/default.nix`、OS の stateVersion は `nix/hosts/linux/default.nix` で管理します。
既存環境でユーザー名を変更する場合は、[公式の変更手順](https://nix-community.github.io/NixOS-WSL/how-to/change-username.html)に従います。
通常の `switch` で改名せず、`boot` で構成を作り、WSL の停止・root での起動・再停止を行って反映します。
Windows / WSL の installer はアカウント名の不一致を検出すると `switch` 前に停止し、この公式の変更手順を案内します。
Home Manager の `home.stateVersion` も同じ `defaults.stateVersion` を参照します。
稼働する NixOS のリリースは `nixos-version`、反映後の generation は次のコマンドで確認できます。

```bash
nixos-rebuild list-generations
readlink -f /run/current-system
```

- [NixOS Wiki: When do I update stateVersion?](https://wiki.nixos.org/wiki/FAQ/When_do_I_update_stateVersion)

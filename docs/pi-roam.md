# Pi Roam の導入

`nix/modules/ai_agents/pi-roam/` が Pi Roam の導入を管理します。
Apple Silicon の macOS 26.2 以降では公式デスクトップアプリ、Linux / NixOS / WSL では公式サーバーを使います。
Linux のデスクトップアプリは[公式でも開発中](https://pi.dev/download)です。

通常の dotfiles 反映でインストールします。

```sh
./install.sh
```

macOS では Home Manager が配置する `Pi Roam.app` を開きます。
NixOS / WSL では次のコマンドを実行し、表示された URL をブラウザーで開きます。

```sh
pi-roam
```

初回のセットアップとモデルへのログインは Pi Roam の画面で行います。
サーバーの自動起動や Radius への登録は設定していません。
既存の Pi CLI は引き続き `pi` で起動します。

無効にする場合は Home Manager で `programs.pi-roam.enable = false;` を設定します。
独自のパッケージは `programs.pi-roam.package` で指定できます。

`task update` が [stable manifest](https://dl.earendil.com/pi-roam/stable/manifest.json) を読み、
Linux サーバー、Node.js、全 OS の machine agent の SHA-256 を照合します。
この manifest は同じ URL で上書きされるため、各アーカイブと同じ build の macOS DMG の URL とハッシュを
`flake.lock` に記録します。反映時に manifest を再取得する必要はありません。
Linux の Node.js は Nix の loader と共有ライブラリーを使い、macOS アプリは公式の署名を保持します。

操作方法は[公式ドキュメント](https://docs.earendil.com/pi/latest/roam)を参照してください。

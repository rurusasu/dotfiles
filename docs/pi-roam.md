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

公式 stable の配布 manifest を `release.json` に保存し、サーバー、Node.js、全 OS の machine agent の SHA-256 を固定しています。
Linux の Node.js は Nix の loader と共有ライブラリーを使うように修正します。
macOS の DMG は `package-darwin.nix` で URL と SHA-256 を固定し、アプリの署名を保持します。
更新時は [stable manifest](https://dl.earendil.com/pi-roam/stable/manifest.json) と同じ build の DMG を確認し、manifest と DMG のハッシュを一緒に更新します。

操作方法は[公式ドキュメント](https://docs.earendil.com/pi/latest/roam)を参照してください。

# Neovim の設定・導入・検証

## 要件と責務

最低 Neovim **0.12**。更新時は `nvim --version` と `:checkhealth vim.lsp` を確認します。

- Neovim 本体の有効化・基本設定・イベント・ユーザーコマンド: `nix/modules/editors/nvim/default.nix`
- 補助コマンド・LSP・整形ツール・toolchain・プラグイン実行依存の導入: `nix/modules/editors/nvim/lsp/<server>.nix` と `plugins/<name>.nix`
- LSP の有効化・サーバー別設定・実行依存: `lsp/<server>.nix`。共通の補完・キー・保存時整形は `lsp/default.nix`
- プラグイン別ファイルの読み込み: `nix/modules/editors/nvim/plugins/default.nix`
- 各プラグインの導入・設定・キー: `plugins/<name>.nix`。Tree-sitter の言語一覧は `plugins/treesitter.nix`
- 設定値・キー・autocmd・ユーザーコマンド: Nixvim の標準 option
- Snacks の PDF プレビュー・ghq 連携・smart 検索: `plugins/snacks.nix`
- 基本キー配列・leader: `default.nix` の `programs.nixvim.keymaps` / `globals`。プラグインのキーは各 `plugins/<name>.nix`
- Marp の導入・共通設定・プレビュー起動と Neovim 連携: `nix/modules/marp/default.nix`

package データ、配布方式、エディタ設定を変更理由ごとに分けます。
共通方針は [パッケージ管理の分割理由](../nix/package-management.md#分割の理由と編集先) を参照してください。

[Nixvim の Home Manager module](https://nix-community.github.io/nixvim/user-guide/install.html) を使い、構成側の `programs.nixvim.enable` で有効化します。`nixvim` input は共通の `nixpkgs` に follows し、`nixpkgs.useGlobalPackages = true` で同じ package set を使います。Neovim 本体は `pkgs.neovim-unwrapped`、補助コマンド・LSP・整形ツール・toolchain は各 `lsp/<server>.nix` と `plugins/<name>.nix` が通常のユーザー PATH へ導入します。

設定値は `opts` / `globals`、キーは `keymaps`、イベントは `autoCmd`、コマンドは `userCommands`、全プラグインの設定は `plugins.<name>.settings` に宣言します。Modes / Incline も Nixvim の標準 plugin factory で型付き option を定義します。Lua の生成・初期化順序・配布は Nixvim が担当し、PDF preview・ウインドウ操作・整形対象の選択などの callback は利用する設定に直接置きます。共有する関数や状態は、その設定を所有する module 内のローカル変数として定義します。

### 設定の配布

`wrapRc = true` / `impureRtp = false` により、Nixvim が設定と補助 Lua を package の runtime に含めます。個別の `.lua` ソースや設定ディレクトリは配布せず、独自の `init.lua` 生成、共通キー用の中間ファイル、XDG への二重配布も行いません。`nixvim-print-init` で生成された起動設定を確認できます。NixOS-WSL も同じ設定を使い、変更は `./install.sh` で反映して Neovim を再起動します。

## Tree-sitter は何が必要か

構文解析とハイライトの実行は Neovim 本体の `vim.treesitter.start()` で行います。したがって、それだけのために nvim-treesitter の Lua プラグインをロードする必要はありません。ただし **言語ごとのパーサーバイナリと対応クエリ** は必要です。Neovim 同梱の少数言語だけでは Python、Nix、TSX などをカバーできません。[Neovim 公式](https://neovim.io/doc/user/treesitter/)

`programs.nixvim.plugins.treesitter.grammarPackages` に対象言語を指定します。パーサーは設定した Tree-sitter package の `builtGrammars` から取得し、対応クエリと組み合わせます。実行時のダウンロード・ビルドは行いません。

プラグインの `setup()` は Nixvim が適用します。callback も Nix の `settings` / `keymaps` / `autoCmd` に宣言します。Sidekick は CLI 連携を使い、未構成の Copilot NES は無効にします。プラグインは Nix の再反映で更新します。

Nix は継承先のクエリ（ecma、jsx、html_tags など）も閉包に含めます。「プラグインコードをロードしない」と「Nix store に nvim-treesitter 由来のパッケージが一切存在しない」は別です。ファイルタイプ `sh` / `javascriptreact` / `typescriptreact` は対応する grammar に明示登録します。

`modes.nvim` のソースは flake input の `modes-nvim` で管理します。更新は `nix flake update modes-nvim` と通常の Nix 反映を使います。

インデントは標準 filetype indent / smartindent を使います。旧 nvim-treesitter の `indent = { enable = true }` と完全に同一の動作ではありません。パーサー未導入時は従来 syntax にフォールバックしますが、ABI 不一致や壊れた query は隠しません。

## LSP

`plugins/lspconfig.nix` が nvim-lspconfig の `lsp/*.lua` を有効にします。各 `lsp/<server>.nix` が `lsp.servers.<name>` と実行依存を管理し、起動・補完・LSP キー登録は Nixvim に任せます。プロジェクトのルート判定には `sqls` を除き各サーバーの標準設定を使います。`package = null` の場合、各モジュールが実行ファイルをユーザーの PATH に導入します。

HTML・CSS・JSON の言語サーバーは、プロジェクト内の `node_modules/.bin` にある同名のファイルを起動しないよう、`cmd` に Nix store 内の実行ファイルを指定します。

| 対象                   | サーバー／実行ファイル | 補足                                                         |
| ---------------------- | ---------------------- | ------------------------------------------------------------ |
| Nix                    | nixd                   | nixfmt による保存時整形                                      |
| Go                     | gopls                  | Go toolchain と gopls を導入                                 |
| Rust                   | rust-analyzer          | rustup・rustfmt と rust-analyzer を導入                      |
| C / C++                | clangd                 | clang-tools に含まれる clangd で補完と整形                   |
| C#                     | csharp-ls              | csharp-ls が使う .NET SDK、保存時整形                        |
| JS / TS / JSX / TSX    | tsc (TS7+)             | 型解析、補完、整形                                           |
| JS / TS などの整形     | oxfmt                  | 上流の定義で Oxfmt または Vite+ のプロジェクトを検出         |
| JS / TS lint           | oxlint                 | 上流の project-local cmd、設定ファイル検出、Astro 対応を維持 |
| HTML                   | html                   | vscode-langservers-extracted で補完と整形                    |
| CSS / SCSS / Less      | cssls                  | vscode-langservers-extracted で補完と整形                    |
| JSON / JSONC           | jsonls                 | スキーマに応じた候補と整形                                   |
| YAML                   | yaml-language-server   | スキーマに応じた候補と整形                                   |
| TOML                   | tombi                  | スキーマに応じた候補と整形                                   |
| Shell                  | bash-language-server   | shfmt で整形                                                 |
| PowerShell             | powershell_es          | PowerShell Editor Services で補完と整形                      |
| Lua                    | lua-language-server    | Lua LS と StyLua を導入                                      |
| Markdown               | marksman / rumdl       | リンクや見出しの補完、rumdl による診断と整形                 |
| SQL                    | sqls                   | SQL の補完と整形、接続した DB のテーブル名と列名の補完       |
| Python lint/format     | ruff                   | hover は ty に任せる                                         |
| Python type/completion | ty                     | ty.toml / pyproject.toml などを root とする                  |

### SQL の接続先をプロジェクトごとに分ける

プロジェクトに [sqls の接続設定](https://github.com/sqls-server/sqls#db-configuration) を `.sqls.yml` として置きます。SQL ファイルのディレクトリから親をたどり、最初の `.git` までにある最も近い設定を使います。設定ごとに `sqls` が起動し、SQLite の相対パスは設定のあるディレクトリが基準になります。

初回や設定変更後は、確認画面で `v` を選び、開いた `.sqls.yml` の内容を確認します。接続を許可する場合はそのバッファで `:trust` を実行し、SQL に戻って `:lsp restart sqls` を実行します。

設定がない場合や信頼していない場合は、ユーザー共通の設定も読み込まずに起動します。`no database connection` と表示されてもキーワード補完と整形は使えます。

### DB の一覧とクエリの実行

`Space db`（`:DBUIToggle`）で vim-dadbod-ui を開閉します。プロジェクトごとに `DB_UI_` で始まる環境変数に接続 URL を設定し、その環境で Neovim を起動します。例えば `DB_UI_NOTES` は一覧に `notes` と表示されます。接続先や認証情報は dotfiles に保存しません。

1. 接続先で `Enter` を押し、`Tables` または `Schemas` を開きます。
2. `New query` で SQL を書き、`Space S`（大文字）で実行します。ビジュアルモードでは選択範囲を実行します。保存時の自動実行は無効です。
3. 結果は `dbout` バッファに表示されます。接続と実行の通知には `vim.notify` を使います。

vim-dadbod は `sqlite3`、`psql`、`mysql` を使います。SQLite の URL に `?mode=ro` があれば `sqlite3 -readonly` で開きます。DBUI の一時クエリはプロジェクト外に作られるため、`sqls` が未接続と表示しても、実行先は DBUI で選んだ接続です。

### TS7 終了時の未解決警告

2026-09-06 の tsc 7.0.2 / Neovim 0.12.5 では、正常な shutdown 要求後にも `context canceled` と exit code 1 を観測しました。dotfiles をロードせず、上流 tsc 設定だけを有効化した隔離プローブでも再現しています。接続・補完は成功していますが、終了コードまで正常とはしていません。通知を隠す workaround は追加しません。[Microsoft の過去の類似ログ](https://github.com/microsoft/typescript-go/issues/3026) は参考であり、同一原因や現在の修正予定を証明するものではありません。

### 保存時の自動整形

ファイルの保存直前に、保存対象のバッファで整形に対応する LSP が接続済みなら、`vim.lsp.buf.format` で整形を終えてから書き込みます。サーバーの起動中や整形に対応するサーバーがないときは、そのまま保存します。手動でも `Space f` で整形できます。

Neovim 標準の動作に従い、整形に対応するすべてのサーバーに依頼します。たとえば Oxfmt を使う TypeScript プロジェクトでは、`tsc` と `oxfmt` の両方が整形を行うことがあります。

各サーバーの解析・整形動作は上流の設定に従います。dotfiles 側で Clippy の実行条件を追加したり、保存時にテストを起動したりはしません。

個人の `~/.dotfiles` や特定ホストの NixOS options を補完対象にする設定は追加しません。Nix フォーマットには nixfmt が別途必要です。

### TOML の診断・補完・整形

`lsp/tombi.nix` で Tombi の言語サーバーを有効にします。Neovim で開くすべての `*.toml` が lint 診断・補完・保存時整形の対象です。サブディレクトリや `.gitignore` に含まれるファイルも対象です。対応するスキーマに並び順の指定があれば、保存時にテーブルのキーと配列の値を並べ替えます。

これらは Neovim の既定値です。プロジェクトの `tombi.toml` や `.tombi.toml` があれば、その設定を優先します。

Tombi が編集中のファイルの診断を返せる場合は、Neovim が取得した結果を使います。整形に失敗したときの通知との重複を防ぎ、修正した行に古いエラーが残らないようにします。

#### Cargo.toml

`plugins/crates.nix` で crates.nvim を有効にし、Neovim 標準の補完でクレート名・バージョン・features の候補を表示します。候補の取得には curl を使い、入力中のクレート名を crates.io に問い合わせます。

依存関係の名前を入力している間は、Tombi の記号候補と置き換え範囲が競合するため、クレート名の補完を優先します。`Ctrl+X Ctrl+O` でも同じ候補が出ます。`↑` / `↓` で選んで `Tab` で確定すると入力途中の名前が置き換わり、`Ctrl+E` でキャンセルすると入力した文字が残ります。

Tombi の内蔵 Cargo スキーマを使い、`[dependencies]`、`[dev-dependencies]`、`[build-dependencies]` のキーを空行で区切ったグループごとにアルファベット順に並べます。依存関係の `features` 配列も並べ替えます。長い配列を含む依存関係の改行を保つため、`Cargo.toml` は TOML 1.0 形式で整形します。

## 標準補完・キー

nvim-cmp、cmp source 群、LuaSnip、friendly-snippets は使用しません。LSP の snippet は標準 `vim.snippet` で展開・移動します。LuaSnip 独自 snippet 集の互換は提供しません。

| 操作                                       | キー                                             |
| ------------------------------------------ | ------------------------------------------------ |
| 候補を開く                                 | 入力途中で `Tab`                                 |
| LSP 補完                                   | `Ctrl+X Ctrl+O`、または届く端末では `Ctrl+Space` |
| バッファ語補完                             | `Ctrl+N/P`                                       |
| パス補完                                   | `Ctrl+X Ctrl+F`                                  |
| 候補選択                                   | `↓` / `↑`                                        |
| 候補確定                                   | `Tab`（未選択なら先頭候補）/ `Ctrl+Y`（選択時）  |
| 改行                                       | `Enter`（補完中は候補をキャンセル）              |
| snippet 移動                               | 補完メニューを閉じた状態で `Tab` / `Shift+Tab`   |
| 補完キャンセル                             | `Ctrl+E`                                         |
| コメント                                   | `gc` / `gcc`                                     |
| 参照・rename・action・implementation・type | `grr / grn / gra / gri / grt`                    |
| 定義・hover                                | `gd` / `K`                                       |

補完に対応する LSP が接続されると、英数字と `_` の入力中に候補が自動で開きます。候補を閉じた後も、挿入モードで `Tab` を押すと再び候補を呼び出せます。たとえば Rust の `use tower` の末尾で `Tab` を押し、`↑` / `↓` で `tower_sessions` を選び、もう一度 `Tab` で確定できます。

この操作は全言語で共通です。補完に対応する LSP が未接続なら、現在のバッファにある単語を候補にします。候補が閉じているときは、スニペット内では次の入力欄への移動を優先し、行頭やインデント中は通常どおり字下げします。

`.` や `::` などは各サーバーが指定した文字で補完を開始します。識別子の入力では [Neovim 標準の補完](https://neovim.io/doc/user/lsp/#lsp-autocompletion)を `vim.lsp.completion.get()` で呼び出します。これにより、`tsc` が受け付けない文字を補完開始文字として送るのを防ぎます。

`completeopt=menu,menuone,noselect,popup` により説明 popup と明示選択を使います。autopairs の Enter 上書きを無効にし、insert-mode の `Ctrl+Y` を redo で奪わないようにしています。

Herdr の terminal prefix も `Ctrl+Space` です。Neovim に届かない環境では `Ctrl+X Ctrl+O` を使ってください。Ghostty の分割・タブ操作キーは割り当てず、ターミナル内の区画は Herdr で管理します。

行番号の左にエラーは `E`、警告は `W`、情報は `I`、ヒントは `H` と表示します。同じ行に複数の診断がある場合は、最も重大なものを優先します。`]d` で次の診断、`[d` で前の診断に移動し、`Space d e` でその行の詳細を確認できます。

`-` は現在のファイルの親ディレクトリを Oil で開きます。`Space Space` は fuzzy file search、`Space g g` は Lazygit、`Space s g` はファイル検索です。

`Space f g` の検索結果は `Tab` で選択し、`Ctrl+Q` で Quickfix に送れます。選択がなければ候補全体を送ります。`[q` / `]q` で検索画面を開き直さずに前後の結果を移動できます。

Oil でも `Ctrl+L` で右のウィンドウへ移動します。ディレクトリを再読み込みするには `Space r r` を押します。

Oil では `gy` でカーソル位置のパスをコピーします。Neovim のカレントディレクトリ配下では相対パスになります。`gd` は権限・サイズ・更新日時の表示を切り替え、`Ctrl+P` は内容をプレビューします。`oil-git.nvim` は未追跡ファイル名を青で表示します。別のペインでステージして Oil に戻ると、編集中の内容を保ったまま色が更新されます。

バッファに名前を追加・編集したり、行を削除・移動したりして、`:w` でファイル操作を反映します。ディレクトリの追加は名前の末尾に `/` を付けます。ヘルプは `g?`、閉じる操作は `Esc` / `Ctrl+C` です。削除は trash に送ります。Sidekick を含むキー一覧は [キーバインド](./keybindings.md) を参照してください。

## Marp

`programs.marp.enable` で nixpkgs の Marp CLI と `marp-preview` を導入します。
共通設定は `programs.marp.settings`、ポートは `programs.marp.preview.port`（既定 8080）で管理します。
設定は `~/.config/marp/config.json` にも公開し、`marp-preview` が Nix store の同じ設定を使います。

CLI は `marp-preview ./slides` でプレビューサーバーを起動します。`package.json` や Bun は不要です。
Neovim では Markdown を保存して `Space marp` または `:MarpPreview` を実行すると、Snacks の下部ターミナルでファイルのあるディレクトリを配信し、準備完了後に既定ブラウザで開きます。
名前のないバッファでは現在の作業ディレクトリを使います。停止は `:MarpStop`、状態確認は `:MarpStatus` です。
通常の `marp` にも同じ共通設定を適用します。設定は Nix の属性セットで宣言し、JSON ファイルを手書きする必要はありません。

## 画像・ターミナル

作業ディレクトリの OSC 7 通知は `default.nix` の `autoCmd` が `vim.api.nvim_ui_send` で送信します。Oil で表示中のディレクトリの通知は `plugins/oil.nix` が管理します。

Snacks は端末の画像対応を自動判定します。Rex では `TERM_PROGRAM=rex` を検出すると、Neovim 内で `SNACKS_GHOSTTY=true` を設定してインライン表示を有効にします。この環境変数を自分で設定している場合は、その値を優先します。

Markdown の段落の先頭に `![ロゴ](logo.png =480x)` や `![ロゴ](logo.png =480x320)` と書くと、Snacks が画像を表示します。サイズ指定は原稿に残り、Neovim での表示サイズはウィンドウに合わせて決まります。

PDF は公式の [`picker.preview` と `picker.config`](https://github.com/folke/snacks.nvim/blob/main/docs/picker.md#️-config) で Poppler の変換処理を指定し、通常のファイル表示とソース別の専用プレビューを維持します。`VimEnter` での内部関数の差し替えは行いません。外部プロセスは `vim.system` で終了コード・10秒上限を確認します。ただし変換待ちは同期なので、大きな PDF の UI 停止を完全には解消していません。

Snacks の terminal と Sidekick の CLI ペインは `wrap` を有効にして横方向の view 移動を禁止し、縦スクロールだけを許可します。`termopen()` と Sidekick の scrollback が使う `nvim_open_term()` は `wrap` を false に戻すため、terminal / buffer の開始後に再適用します。

leader の Space は terminal mode のマッピングに使いません。`Space` で始まる terminal mode のマッピングがあると、shell へ送る space が `timeoutlen` まで確定待ちになり、入力が反映されていないように見えます。Snacks terminal の toggle は normal mode の `Space t t` / `Space t f` のみとし、terminal 内からは `<C-q>`（または `<C-\><C-n>`）で terminal mode を抜けてから切り替えます。`<C-q>` は `default.nix` の terminal mode 全体のマッピングで、Snacks 既定の `<Esc><Esc>` は `term_normal = false` により無効化しています。Esc は常に shell / CLI へ渡ります。

floating terminal は Snacks の標準機能を使います。`Space t f` で開閉し、隠しても同じターミナルを再表示できます。
独自の位置・サイズ保存、比率の永続化、リサイズ時の再生成は行いません。表示とリサイズは Snacks に任せます。
terminal の表示設定は `globals.dotfiles_terminal_options` が所有します。

## 検証

リポジトリのルートから実行します。作業ツリーの未追跡ファイルを含めて検証する場合は `path:.`、コミット済み checkout は通常の `.` を使えます。

```bash
nix build path:.#checks.aarch64-darwin.neovim-native --no-link
# Linux x86_64: checks.x86_64-linux.neovim-native
task test:bash
```

実 LSP テストは設定済み Nixvim と PATH 上の ty・ruff・TS7 の tsc を使います。上流の起動定義を調べる場合は `:lua vim.print(vim.api.nvim_get_runtime_file('lsp/tsc.lua', false))` で確認できます。テストは一時バッファを使い、プロジェクトファイルを保存しません。

```bash
nvim --headless -i NONE \
  -c 'lua local ok, err = pcall(dofile, "nix/tests/build/modules/editors/nvim/lsp-integration.lua"); if not ok then print(err); vim.cmd("cquit 1") end' \
  -c 'qa!'
```

全 plugin の起動テストは `neovim-native` に含まれます。一時 HOME / XDG 環境で、本番と同じ Nixvim package を通常起動します。テスト用の init や plugin pack は別途生成・配置しません。ホストへの反映は不要です。

headless テストでは terminal・画像の描画、IME・キーバインドの実入力を検証できません。これらと Linux の実機動作は対応環境で別途確認してください。

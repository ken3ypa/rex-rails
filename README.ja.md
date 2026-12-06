<div align="center">

# rex-rails

**[Rex](https://www.superlogical.com/rex) ターミナルワークスペース向けの RubyMine 風 Rails ワークベンチ**

*Rails 起動待ちゼロ · Pure Lua 5.1 · `Gemfile` 編集不要 · 全ローカル Rails リポジトリ＆Git worktree 横断対応*

[![CI](https://img.shields.io/github/actions/workflow/status/ken3ypa/rex-rails/ci.yml?branch=main&style=for-the-badge&label=CI)](https://github.com/ken3ypa/rex-rails/actions/workflows/ci.yml)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72?style=for-the-badge&logo=lua&logoColor=white)](https://www.superlogical.com/rex/docs/reference/lua)
[![License: MIT](https://img.shields.io/github/license/ken3ypa/rex-rails?style=for-the-badge)](LICENSE)

<p>
  <a href="README.md">English</a> | <strong>日本語</strong>
</p>

<p>
  <a href="#なぜ-rex-rails-か">特徴</a> ·
  <a href="#機能一覧">機能一覧</a> ·
  <a href="#インストール">インストール</a> ·
  <a href="#設定オプション">設定</a> ·
  <a href="#開発テスト">テスト</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

<img src="assets/demo.gif" alt="rex-rails ワークフローデモ：双方向 FK ジャンプ付き Schema Inspector、AI エージェント用 Markdown コピー、Jump to Related、関連 RSpec スプリット実行" width="900" />

<sub><i>デモ：Schema Inspector＆双方向 FK ジャンプ → AI エージェント用 Markdown コピー → Jump to Related → 関連 RSpec スプリット実行</i></sub>

</div>

---

## なぜ `rex-rails` か？

ターミナルエディタと AI コーディングエージェント（Claude Code / Codex / Antigravity など）を組み合わせて Rex 上で Rails 開発をしているとき、**RubyMine** や **VS Code の Ruby 拡張** から一番恋しくなるのが「爆速のスキーマ参照」「関連ファイル間のジャンプ」「マイグレーション確認」「Gem ソース閲覧」「差分に関連する RSpec の即実行」です。

`rex-rails` はチームの `Gemfile` を一切汚さず、`rails runner` の起動も待たず、Pure Lua 5.1 の静的解析だけでこれらを Rex のネイティブ Command Palette（`Cmd+Shift+P`）とスプリットペインに統合します。

---

## 機能一覧

すべてのアクションは **`Rails`** カテゴリに登録されます（すべてのサブメニューで `Esc` で 1 つ前に戻れます）。

| RubyMine / VS Code 相当 | `rex-rails` アクション | 仕組み |
| --- | --- | --- |
| Database Schema / Structure | **`Rails: Schema Inspector…`** (`rails_schema`) | `db/schema.rb`・`db/structure.sql`（MySQL / PostgreSQL）・Rails 7/8 multi-DB スキーマを Lua でゼロブート解析。日本語/英語コメント検索、双方向 FK ジャンプ（履歴戻る対応）、関連マイグレーション検索、AI エージェント向け Markdown コピー（単体 / FK 先まとめ出力） |
| 横断カラム検索 | **`Rails: Search Columns…`** (`rails_schema_columns`) | 全テーブルの `table.column` とコメントを横断あいまい検索し、そのままテーブル詳細へジャンプ |
| Related Symbol (`Ctrl+Cmd+Up`) | **`Rails: Jump to Related…`** (`rails_related`) | Model / Controller / Spec / Factory / Serializer・Policy・Form / View / Schema を行き来 |
| Pending Migrations & 履歴 | **`Rails: Migrations…`** (`rails_migrations`) | `db/migrate/*.rb` を新しい順に表示。ゼロブートで `[PENDING]` を検知し、`db:migrate` / `up` / `down` / `redo` をスプリット実行 |
| 差分関連テスト実行 | **`Rails: Run Related RSpec…`** (`rails_rspec_related`) | 作業ツリー（`git status`）およびブランチ差分（`main...HEAD`）から対応する Spec（View・Factory・Packwerk packs 含む）を自動解決してスプリット実行 |
| テストファイル検索 / 再実行 | **`Rails: Run RSpec File…`** (`rails_rspec_file`) | `spec/**/*_spec.rb`（および `packs/`）をあいまい検索して実行、または直前の RSpec を再実行 |
| 失敗テストのみ再実行 | **`Rails: Rerun Failed RSpec`** (`rails_rspec_failed`) | `bundle exec rspec --only-failures` を持続スプリットペインで実行 |
| External Libraries / `bundle open` | **`Rails: Open Gem Source…`** (`rails_gem_source`) | `Gemfile.lock` を解析して `bundle info --path` をキャッシュし、エディタ / シェル / [`leaf`](https://github.com/DeepanshuMishraa/leaf)（README）で開く |
| Run Anything (`Ctrl` × 2) | **`Rails: Run Anything…`** (`rails_run`) | `rails c` / `rails routes -g` / `db:migrate*` / `db:test:prepare` / 差分のみ RuboCop / `bin/dev` をスプリット起動 |

### 特徴的なポイント

- **Worktree & エージェントペイン対応**：OS レベルのフォアグラウンド/子プロセス `cwd` を優先して Rails ルートを解決するため、フォーカス中ペインで Claude Code や Codex が動いたままでも動作します。
- **macOS UTF-8 クリップボード対策**：`launchd` 下の `pbcopy` で日本語テーブル/カラムコメントの Markdown コピーが欠落しないよう UTF-8 ロケールを明示しています。

---

## インストール

### [Amber](https://github.com/rawnly/amber) を使う場合

```lua
-- ~/.config/rex/init.lua
amber.setup({
  plugins = {
    {
      "ken3ypa/rex-rails",
      opts = {
        keybindings = {
          rails_schema = "ctrl+b>r>s",
          rails_schema_columns = "ctrl+b>r>c",
          rails_related = "ctrl+b>r>j",
          rails_migrations = "ctrl+b>r>m",
          rails_rspec_related = "ctrl+b>r>t",
          rails_rspec_file = "ctrl+b>r>p",
          rails_rspec_failed = "ctrl+b>r>f",
          rails_gem_source = "ctrl+b>r>g",
          rails_run = "ctrl+b>r>r",
        },
      },
    },
  },
})
```

```sh
amber install ken3ypa/rex-rails
```

### [lazy.rex](https://github.com/TaterDoge/lazy.rex) を使う場合

```lua
return {
  {
    "ken3ypa/rex-rails",
    opts = {
      keybindings = {
        rails_schema = "ctrl+b>r>s",
        rails_schema_columns = "ctrl+b>r>c",
        rails_related = "ctrl+b>r>j",
        rails_migrations = "ctrl+b>r>m",
        rails_rspec_related = "ctrl+b>r>t",
        rails_rspec_file = "ctrl+b>r>p",
        rails_rspec_failed = "ctrl+b>r>f",
        rails_gem_source = "ctrl+b>r>g",
        rails_run = "ctrl+b>r>r",
      },
    },
  },
}
```

### 手動インストール（`~/.config/rex/init.lua`）

```sh
git clone https://github.com/ken3ypa/rex-rails ~/.config/rex/plugins/rex-rails
```

```lua
-- ~/.config/rex/init.lua
local dir = assert(package.path:match("^(.-)%?%.lua;"))
package.path = dir .. "plugins/rex-rails/lua/?.lua;"
  .. dir .. "plugins/rex-rails/lua/?/init.lua;"
  .. package.path

require("rex-rails").setup({
  keybindings = {
    rails_schema = "ctrl+b>r>s",
    rails_schema_columns = "ctrl+b>r>c",
    rails_related = "ctrl+b>r>j",
    rails_migrations = "ctrl+b>r>m",
    rails_rspec_related = "ctrl+b>r>t",
    rails_rspec_file = "ctrl+b>r>p",
    rails_rspec_failed = "ctrl+b>r>f",
    rails_gem_source = "ctrl+b>r>g",
    rails_run = "ctrl+b>r>r",
  },
})
```

```sh
rex config check
rex config reload
```

---

## 設定オプション

すべての項目は省略可能です。

```lua
require("rex-rails").setup({
  -- モデル・スキーマ・マイグレーション・Gem を開くエディタ
  -- 既定は $EDITOR / $VISUAL（未設定時は nvim -> vim -> hx -> vi を自動検出）
  -- GUI エディタ（code, cursor, zed, subl）指定時は余計なスプリットを残さず起動
  editor = nil,

  -- bundle / rspec / rails 実行用ログインシェル（既定は $SHELL または /bin/zsh）
  shell = nil,

  -- シェル引数（既定は { "-lc" }。rbenv/mise/asdf を ~/.zshrc のみで初期化している場合は { "-ilc" }）
  shell_args = nil,

  -- RSpec 実行コマンド
  rspec_cmd = "bundle exec rspec",

  -- Run Anything での差分 RuboCop 実行コマンド
  rubocop_cmd = "bundle exec rubocop",

  -- スプリット方向（"horizontal" / "vertical"）
  split_direction = "horizontal",

  -- 任意のキーバインド設定: { [action_name] = "<rex key sequence>" }
  keybindings = {},
})
```

---

## 開発・テスト

```sh
# Lua 5.1 単体テスト + 実物 `rex config check --json` 検証を実行
./tests/run.sh

# 手元の Rails リポジトリに対してベンチマーク検証する場合（コロン区切り）
REX_RAILS_TEST_PROJECTS="/path/to/app1:/path/to/app2" ./tests/run.sh
```

導入・トラブルシュート用のエージェントスキルは [`skills/rex-rails/SKILL.md`](skills/rex-rails/SKILL.md) に同梱しています。

## コントリビューション・セキュリティ

- PR・Issue は歓迎です。詳細は [CONTRIBUTING.md](CONTRIBUTING.md) と [CHANGELOG.md](CHANGELOG.md) を参照してください。
- セキュリティ上の問題は [SECURITY.md](SECURITY.md) に従い非公開で報告してください。

## ライセンス

MIT

<div align="center">

# rex-rails

**RubyMine-inspired Rails workbench for the [Rex](https://www.superlogical.com/rex) terminal workspace.**

*Zero Rails boot time · Pure Lua 5.1 · No `Gemfile` edits · Works across every local Rails repo & Git worktree*

[![CI](https://img.shields.io/github/actions/workflow/status/ken3ypa/rex-rails/ci.yml?branch=main&style=for-the-badge&label=CI)](https://github.com/ken3ypa/rex-rails/actions/workflows/ci.yml)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72?style=for-the-badge&logo=lua&logoColor=white)](https://www.superlogical.com/rex/docs/reference/lua)
[![License: MIT](https://img.shields.io/github/license/ken3ypa/rex-rails?style=for-the-badge)](LICENSE)

<p>
  <strong>English</strong> | <a href="README.ja.md">日本語</a>
</p>

<p>
  <a href="#why-rex-rails">Why</a> ·
  <a href="#workflow-at-a-glance">Workflow</a> ·
  <a href="#install">Install</a> ·
  <a href="#configuration">Configuration</a> ·
  <a href="#development--testing">Development</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

<img src="assets/demo.gif" alt="rex-rails workflow demo: Schema Inspector with bidirectional FK jump and Markdown copy, Jump to Related, and Related RSpec Split" width="900" />

<sub><i>Demo: Schema Inspector &amp; bidirectional FK jump → Markdown copy for AI agents → Jump to Related → Related RSpec split pane</i></sub>

</div>

---

## Why `rex-rails`?

When developing Rails apps inside Rex with terminal editors and AI coding agents (Claude Code, Codex, Antigravity, etc.), the things you miss most from **RubyMine** or **VS Code Ruby extensions** are fast schema lookup, jumping between related Rails files, browsing migrations, inspecting gem source code, and running specs related to your diff — without editing the team's `Gemfile` or waiting for `rails runner` to boot.

`rex-rails` brings those workflows straight into Rex's native Command Palette (`Cmd+Shift+P`) and split panes:

| RubyMine / VS Code feature | `rex-rails` action | How it works |
| --- | --- | --- |
| Database Schema / Structure tool | **`Rails: Schema Inspector…`** (`rails_schema`) | Parses `db/schema.rb`, `db/structure.sql` (MySQL & PostgreSQL), and multi-DB schemas in Lua with bidirectional FK jumps & table migration lookup |
| Cross-table Column Search | **`Rails: Search Columns…`** (`rails_schema_columns`) | Fuzzy-searches columns & comments across every table and jumps directly into the table inspector |
| Related Symbol (`Ctrl+Cmd+Up`) | **`Rails: Jump to Related…`** (`rails_related`) | Navigates between Model, Controller, Specs, Factory, Serializer/Policy/Form, Views, and Schema |
| Pending Migrations & DB History | **`Rails: Migrations…`** (`rails_migrations`) | Lists `db/migrate/*.rb` newest-first with zero-boot `[PENDING]` detection and `migrate:up/down/redo` actions |
| `Cmd+Shift+T` Related Test Runner | **`Rails: Run Related RSpec…`** (`rails_rspec_related`) | Maps working-tree (`git status`) AND branch-diff (`main...HEAD`) files to matching specs (incl. views, factories, Packwerk packs) |
| Fuzzy Test Launcher / Rerun Last | **`Rails: Run RSpec File…`** (`rails_rspec_file`) | Fuzzy-searches all `spec/**/*_spec.rb` files or reruns the last RSpec command |
| Rerun Failed Tests | **`Rails: Rerun Failed RSpec`** (`rails_rspec_failed`) | Runs `bundle exec rspec --only-failures` in a persistent split pane |
| External Libraries / Bundler Open | **`Rails: Open Gem Source…`** (`rails_gem_source`) | Parses `Gemfile.lock`, caches `bundle info --path`, opens in editor, shell, or [`leaf`](https://github.com/DeepanshuMishraa/leaf) |
| Run Anything (`Ctrl` × 2) | **`Rails: Run Anything…`** (`rails_run`) | Launches `rails c`, `rails routes -g`, `db:migrate*`, `db:test:prepare`, diff-only `rubocop`, or `bin/dev` in a split |

---

## Workflow at a Glance

```text
Focused Rex pane (inside any Rails repo or Git worktree)
   │
   ├─► Cmd+Shift+P → "Rails: Schema Inspector…"  (or ctrl+b > r > s)
   │     ├─ Switch between multi-DB schema files (schema.rb, structure.sql, queue_schema.rb, ...)
   │     ├─ Fuzzy-search tables by name OR Japanese/English table comment
   │     └─ Pick a table:
   │           ├─ Open model (app/models/<singular>.rb, incl. namespaces) in $EDITOR
   │           ├─ Jump to exact line in db/schema.rb or db/structure.sql
   │           ├─ Preview schema read-only in leaf
   │           ├─ Search related migrations in db/migrate/*.rb
   │           ├─ Copy Markdown summary (single table OR + FK target tables for AI agents)
   │           └─ Browse columns, indexes (jump to DDL line), FKs, & Referenced By (click to jump!)
   │
   ├─► "Rails: Search Columns…"  (or ctrl+b > r > c)
   │     └─ Fuzzy-search `table.column` & comments across every table → jump to table inspector
   │
   ├─► "Rails: Jump to Related…"  (or ctrl+b > r > j)
   │     └─ Pick a file (modified files on top) → jump to Model / Controller / Spec / Factory / View / Schema
   │
   ├─► "Rails: Migrations…"  (or ctrl+b > r > m)
   │     └─ Zero-boot [PENDING] detection → open file or run db:migrate / up / down / redo / test:prepare
   │
   ├─► "Rails: Run Related RSpec…"  (or ctrl+b > r > t)
   │     └─ Detects working-tree & branch-diff changes → runs matching spec(s) or reruns last spec
   │
   ├─► "Rails: Run RSpec File…"  (or ctrl+b > r > p)
   │     └─ Fuzzy-search any spec file across spec/ (and packs/)
   │
   ├─► "Rails: Open Gem Source…"  (or ctrl+b > r > g)
   │     └─ Fuzzy-search Gemfile.lock → open source in editor / shell / leaf (README)
   │
   └─► "Rails: Run Anything…"  (or ctrl+b > r > r)
         └─ rails c · routes -g · db:migrate* · db:test:prepare · rubocop (diff) · bin/dev
```

### Schema Inspector Highlights

- **Both `db/schema.rb` and `db/structure.sql` (plus Rails 7/8 multi-DB)**: supports Ruby ActiveRecord DSL (including implicit PK, `add_index`, `add_foreign_key` column inference, lambda defaults), MySQL DDL (`` CREATE TABLE `...` ``, `KEY`, `UNIQUE KEY`, `FULLTEXT KEY`, `CONSTRAINT ... FOREIGN KEY`, `COMMENT '...'`), and PostgreSQL DDL (`CREATE TABLE public....`, `CREATE [UNIQUE] INDEX` incl. expressions, multi-line `ALTER TABLE ... ADD CONSTRAINT PRIMARY/FOREIGN KEY`, and `COMMENT ON TABLE / COLUMN`).
- **Bidirectional relation traversal**: click any `FK` or `Referenced by` row to jump straight to that table, with `← Back` history navigation.
- **Agent-friendly Markdown export**: copy a clean Markdown schema table (or bundle directly referenced FK tables together) and paste it straight into your coding agent pane.
- **Worktree & agent-pane aware**: resolves the Rails root from OS-level foreground/child process `cwd` first (falling back to OSC 7 `pwd`), so it works even while a coding agent is running in the focused pane.

---

## Install

### With [Amber](https://github.com/rawnly/amber)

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

Then install and reload:

```sh
amber install ken3ypa/rex-rails
```

### With [lazy.rex](https://github.com/TaterDoge/lazy.rex)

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

### Manual (`~/.config/rex/init.lua`)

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

Validate and reload Rex:

```sh
rex config check
rex config reload
```

---

## Configuration

All options are optional:

```lua
require("rex-rails").setup({
  -- Editor for opening models, schema definitions, migrations, and gem directories.
  -- Defaults to $EDITOR / $VISUAL, falling back to nvim -> vim -> hx -> vi (cached).
  -- Supports arguments (e.g. "code --wait", "nvim -u NONE") and GUI editors
  -- ("code", "code-insiders", "cursor", "zed", "subl") without leaving an extra split behind.
  editor = nil,

  -- Login shell used for `bundle` / `rspec` / `rails` commands (defaults to $SHELL or /bin/zsh).
  shell = nil,

  -- Shell flags passed before the command (defaults to { "-lc" }).
  -- Tip (macOS zsh): `zsh -lc` reads ~/.zprofile, not ~/.zshrc. If rbenv/mise/asdf is
  -- initialized only in ~/.zshrc, move its PATH/shims setup to ~/.zprofile or set `{ "-ilc" }`.
  shell_args = nil,

  -- Command prefix for RSpec actions.
  rspec_cmd = "bundle exec rspec",

  -- Command prefix for diff-only RuboCop in Run Anything.
  rubocop_cmd = "bundle exec rubocop",

  -- Split orientation for RSpec, editors, and Run Anything panes: "horizontal" or "vertical".
  split_direction = "horizontal",

  -- Optional keybindings map: { [action_name] = "<rex key sequence>" }
  keybindings = {},
})
```

### Command Palette Keywords

Every action registers under the **`Rails`** category with search keywords, so you can trigger them with short queries in `Cmd+Shift+P`:

- `schema`, `schemainspector`, `table`, `db` → **Rails: Schema Inspector…**
- `column`, `columns`, `field` → **Rails: Search Columns…**
- `related`, `jump`, `goto`, `model`, `controller`, `factory` → **Rails: Jump to Related…**
- `migration`, `migrate`, `pending` → **Rails: Migrations…**
- `rspec`, `spec`, `related`, `branch` → **Rails: Run Related RSpec…**
- `rspec`, `file`, `search` → **Rails: Run RSpec File…**
- `failed`, `rerun` → **Rails: Rerun Failed RSpec (--only-failures)**
- `gem`, `bundle`, `gemfile` → **Rails: Open Gem Source…**
- `routes`, `migrate`, `console`, `rubocop` → **Rails: Run Anything…**

---

## Development & Testing

```sh
# Runs standalone Lua 5.1 unit tests + real `rex config check --json` verification
./tests/run.sh

# Optionally benchmark against your own local Rails repos (colon-separated):
REX_RAILS_TEST_PROJECTS="/path/to/app1:/path/to/app2" ./tests/run.sh
```

An agent skill for automated installation and troubleshooting is bundled at [`skills/rex-rails/SKILL.md`](skills/rex-rails/SKILL.md).

## Contributing & Security

- Contributions are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).
- To report a security issue privately, see [SECURITY.md](SECURITY.md).

## License

MIT

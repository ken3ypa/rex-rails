<div align="center">

# rex-rails

RubyMine-style Rails plugin for the [Rex](https://www.superlogical.com/rex) terminal workspace.

[![CI](https://img.shields.io/github/actions/workflow/status/ken3ypa/rex-rails/ci.yml?branch=main&style=for-the-badge&label=CI)](https://github.com/ken3ypa/rex-rails/actions/workflows/ci.yml)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72?style=for-the-badge&logo=lua&logoColor=white)](https://www.superlogical.com/rex/docs/reference/lua)
[![License: MIT](https://img.shields.io/github/license/ken3ypa/rex-rails?style=for-the-badge)](LICENSE)

<p>
  <a href="#why">Why</a> ·
  <a href="#actions">Actions</a> ·
  <a href="#schema-inspector">Schema inspector</a> ·
  <a href="#install">Install</a> ·
  <a href="#configuration">Configuration</a> ·
  <a href="#development-and-testing">Development</a> ·
  <a href="CHANGELOG.md">Changelog</a>
</p>

<img src="assets/demo.gif" alt="rex-rails demo showing the Schema Inspector, foreign key jumps, Markdown export, Jump to Related, and running related RSpec files in a split" width="900" />

<sub><i>Inspecting a table schema, jumping across foreign keys, copying Markdown for a coding agent, jumping to related files, and running diff-matched RSpec in a split pane.</i></sub>

</div>

## Why

When you work on Rails apps in Rex with a terminal editor and coding agents (Claude Code, Codex, Antigravity), the features you miss from RubyMine or VS Code Ruby extensions are quick schema lookup, jumping between related Rails files, checking pending migrations, opening gem source code, and running the specs for your current diff.

`rex-rails` implements those actions in pure Lua 5.1 inside Rex's Command Palette (`Cmd+Shift+P`) and split panes. It does not touch `Gemfile`, does not boot `rails runner`, and works across local Rails repositories and Git worktrees.

## Actions

Every action registers under the `Rails` category in `Cmd+Shift+P`. In submenus, press `Esc` to go back one level.

| RubyMine / VS Code equivalent | Action | How it works |
| --- | --- | --- |
| Database Schema / Structure | **Rails: Schema Inspector…** (`rails_schema`) | Parses `db/schema.rb`, `db/structure.sql` (MySQL and PostgreSQL), and Rails 7/8 multi-DB schemas in Lua, with bidirectional foreign key jumps, table migration lookup, and Markdown copy |
| Cross-table column search | **Rails: Search Columns…** (`rails_schema_columns`) | Fuzzy-searches `table.column` names and comments across all tables and opens the matching table inspector |
| Related Symbol (`Ctrl+Cmd+Up`) | **Rails: Jump to Related…** (`rails_related`) | Switches between Model, Controller, Specs, Factory, Serializer/Policy/Form, Views, and Schema (modified files sorted to the top) |
| Pending Migrations & history | **Rails: Migrations…** (`rails_migrations`) | Lists `db/migrate/*.rb` newest-first, marks `[PENDING]` without booting Rails, and runs `db:migrate`, `up`, `down`, `redo`, or `test:prepare` in a split |
| Related test runner (`Cmd+Shift+T`) | **Rails: Run Related RSpec…** (`rails_rspec_related`) | Resolves working-tree (`git status`) and branch-diff (`main...HEAD`) files to matching specs (including views, factories, and Packwerk packs) and runs them in a split |
| Fuzzy test launcher / rerun last | **Rails: Run RSpec File…** (`rails_rspec_file`) | Fuzzy-searches `spec/**/*_spec.rb` (and `packs/`) or reruns the last RSpec command |
| Rerun failed tests | **Rails: Rerun Failed RSpec** (`rails_rspec_failed`) | Runs `bundle exec rspec --only-failures` in a split pane |
| External Libraries / `bundle open` | **Rails: Open Gem Source…** (`rails_gem_source`) | Parses `Gemfile.lock`, caches `bundle info --path`, and opens the gem in your editor, a shell split, or [`leaf`](https://github.com/DeepanshuMishraa/leaf) (README) |
| Run Anything (`Ctrl` x 2) | **Rails: Run Anything…** (`rails_run`) | Opens `rails c`, `rails routes -g`, `db:migrate*`, `db:test:prepare`, diff-only `rubocop`, or `bin/dev` in a split |

## Schema inspector

The schema parser handles `db/schema.rb`, `db/structure.sql`, and Rails 7/8 multi-DB files (`queue_schema.rb`, `cache_schema.rb`, and similar) without booting Rails:

- Ruby ActiveRecord DSL: implicit primary keys, `add_index`, `add_foreign_key` column inference, and lambda defaults.
- MySQL DDL: `` CREATE TABLE `...` ``, `KEY`, `UNIQUE KEY`, `FULLTEXT KEY`, `CONSTRAINT ... FOREIGN KEY`, and `COMMENT '...'`.
- PostgreSQL DDL: `CREATE TABLE public....`, `CREATE [UNIQUE] INDEX` (including expression indexes), multi-line `ALTER TABLE ... ADD CONSTRAINT PRIMARY/FOREIGN KEY`, and `COMMENT ON TABLE / COLUMN`.

From a table view, you can search by table name or Japanese/English comment, jump to the model file or exact DDL line, preview the schema read-only in `leaf`, search `db/migrate/*.rb` for migrations mentioning that table, or copy the schema (alone or with directly referenced FK tables) as Markdown for a coding agent. Selecting any `FK` or `Referenced by` row jumps to that table and pushes the previous table onto a `← Back` stack.

To support Git worktrees and coding-agent panes, `rex-rails` resolves the Rails root from the OS-level foreground or child process `cwd` first and falls back to OSC 7 `pwd`, so it keeps working when an agent is active in the focused pane.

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

Install the plugin:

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

Check the config and reload Rex:

```sh
rex config check
rex config reload
```

## Configuration

Defaults are shown below. Pass only the fields you want to change.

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
  -- macOS zsh note: `zsh -lc` reads ~/.zprofile, not ~/.zshrc. If rbenv/mise/asdf is
  -- initialized only in ~/.zshrc, move its PATH/shims setup to ~/.zprofile or set `{ "-ilc" }`.
  shell_args = nil,

  -- Command prefix for RSpec actions.
  rspec_cmd = "bundle exec rspec",

  -- Command prefix for diff-only RuboCop in Run Anything.
  rubocop_cmd = "bundle exec rubocop",

  -- Split orientation for RSpec, editors, and Run Anything panes: "horizontal" or "vertical".
  split_direction = "horizontal",

  -- When a frex Viewer pane ("Viewer") is already open in the same Rex tab, open regular files
  -- in it instead of spawning another editor split (falls back automatically when absent).
  frex_viewer = true,

  -- Optional keybindings map: { [action_name] = "<rex key sequence>" }
  keybindings = {},
})
```

### Command palette keywords

Actions register search keywords so you can find them with short queries in `Cmd+Shift+P`:

- `schema`, `schemainspector`, `table`, `db`: **Rails: Schema Inspector…**
- `column`, `columns`, `field`: **Rails: Search Columns…**
- `related`, `jump`, `goto`, `model`, `controller`, `factory`: **Rails: Jump to Related…**
- `migration`, `migrate`, `pending`: **Rails: Migrations…**
- `rspec`, `spec`, `related`, `branch`: **Rails: Run Related RSpec…**
- `rspec`, `file`, `search`: **Rails: Run RSpec File…**
- `failed`, `rerun`: **Rails: Rerun Failed RSpec (--only-failures)**
- `gem`, `bundle`, `gemfile`: **Rails: Open Gem Source…**
- `routes`, `migrate`, `console`, `rubocop`: **Rails: Run Anything…**

## Development and testing

```sh
# Standalone Lua 5.1 unit tests + real `rex config check --json` validation
./tests/run.sh

# Optionally benchmark against your own local Rails repos (colon-separated):
REX_RAILS_TEST_PROJECTS="/path/to/app1:/path/to/app2" ./tests/run.sh
```

An agent skill for installing and troubleshooting `rex-rails` is included at [`skills/rex-rails/SKILL.md`](skills/rex-rails/SKILL.md).

## Contributing and security

- Pull requests and issues are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md) and [CHANGELOG.md](CHANGELOG.md).
- Report security issues privately using the instructions in [SECURITY.md](SECURITY.md).

## License

MIT

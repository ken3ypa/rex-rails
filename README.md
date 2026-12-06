# rex-rails

[![CI](https://img.shields.io/github/actions/workflow/status/ken3ypa/rex-rails/ci.yml?branch=main&label=CI)](https://github.com/ken3ypa/rex-rails/actions/workflows/ci.yml)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72)](https://www.superlogical.com/rex/docs/reference/lua)
[![License: MIT](https://img.shields.io/github/license/ken3ypa/rex-rails)](LICENSE)

Rails plugin for the [Rex](https://www.superlogical.com/rex) terminal workspace.

Provides schema lookup, related-file navigation, migration management, diff-based RSpec runs, gem source browsing, and common Rails commands from Rex's Command Palette (Cmd+Shift+P) and split panes. Written in pure Lua 5.1 without touching Gemfile or booting `rails runner`, and works across Git worktrees and coding-agent panes.

![rex-rails demo](assets/demo.gif)

## Actions

Every action registers under the Rails category in Cmd+Shift+P. Press Esc in submenus to go back one level.

| Action | ID | Description |
| --- | --- | --- |
| Rails: Schema Inspector… | `rails_schema` | Parses `db/schema.rb`, `db/structure.sql` (MySQL and PostgreSQL), and Rails 7/8 multi-DB schemas with on-demand model `enum`/association lookup, bidirectional jumps, table migration lookup, and Markdown copy. |
| Rails: Search Columns… | `rails_schema_columns` | Fuzzy-searches `table.column` names and comments across all tables and opens the matching table inspector. |
| Rails: Search Routes… | `rails_routes` | Fuzzy-searches cached `rails routes` output (invalidated on `config/routes*` changes) and jumps directly to the controller `def <action>` line or runs matching specs. |
| Rails: Jump to Related… | `rails_related` | Switches between Model, Controller, Specs, Factory, Serializer/Policy/Form, Views, and Schema (modified files sorted first). |
| Rails: Migrations… | `rails_migrations` | Lists `db/migrate/*.rb` newest-first, marks pending and branch-added migrations, supports one-click rollback of branch migrations, and runs `db:migrate`, `up`, `down`, `redo`, `status`, or `test:prepare`. |
| Rails: Run Related RSpec… | `rails_rspec_related` | Maps working-tree (`git status`) and branch-diff (`main...HEAD`) files to matching specs (including views, factories, monorepos, and Packwerk packs) and runs them in a split. |
| Rails: Run RSpec File… | `rails_rspec_file` | Fuzzy-searches `spec/**/*_spec.rb` (and `packs/`) or reruns the last RSpec command. |
| Rails: Rerun Failed RSpec | `rails_rspec_failed` | Lists failed examples from the tab's `rspec` pane output or `.rspec_status` / `spec/examples.txt` to rerun a single example or jump to its line (or runs `--only-failures` immediately when none are cached). |
| Rails: Open Gem Source… | `rails_gem_source` | Parses `Gemfile.lock`, caches `bundle info --path`, and opens the gem in your editor, a shell split, or [leaf](https://github.com/DeepanshuMishraa/leaf) (README). |
| Rails: Run Anything… | `rails_run` | Opens `rails c`, `rails routes -g`, `db:migrate*`, `db:test:prepare`, diff-only `rubocop`, or `bin/dev` in a split. |

## Schema inspector

The Lua parser reads `db/schema.rb`, `db/structure.sql`, and multi-DB files (`queue_schema.rb`, `cache_schema.rb`, etc.) without booting Rails:

- ActiveRecord DSL: implicit and composite primary keys (`primary_key: [...]`), multi-line definitions, `t.timestamps`, indexes, foreign key column inference, and lambda defaults.
- MySQL DDL: `CREATE TABLE`, `KEY` / `UNIQUE KEY` / `FULLTEXT KEY`, foreign key constraints, and table/column comments (case-insensitive).
- PostgreSQL DDL: `CREATE TABLE` (including inline constraints), `CREATE [UNIQUE] INDEX` (including expression indexes), multi-line and multi-constraint `ALTER TABLE`, and `COMMENT ON`.

From a table view, you can search by table name or Japanese/English comment, inspect on-demand `enum` values and model associations (`belongs_to`/`has_many`/`has_one` even without DB foreign keys), reload the schema cache, jump to the model file or exact DDL line, preview the schema in leaf, find migrations referencing the table, or copy the schema (alone or with directly related tables) as Markdown. Selecting any FK, Referenced by, or model association row jumps to that table and pushes the previous table onto a Back stack. When any picker exceeds 2,000 items, rex-rails displays the truncation count and offers a `Filter all N items…` prompt to narrow across the full dataset.

To keep working inside Git worktrees and coding-agent panes, rex-rails resolves the Rails root from the OS-level foreground or child process cwd first and falls back to OSC 7 pwd.

## Install

### With [Amber](https://github.com/rawnly/amber)

```lua
-- ~/.config/rex/init.lua
amber.setup({
  plugins = {
    { "ken3ypa/rex-rails", opts = {} },
  },
})
```

```sh
amber install ken3ypa/rex-rails
```

### With [lazy.rex](https://github.com/TaterDoge/lazy.rex)

```lua
return {
  { "ken3ypa/rex-rails", opts = {} },
}
```

### Manual

```sh
git clone https://github.com/ken3ypa/rex-rails ~/.config/rex/plugins/rex-rails
```

```lua
-- ~/.config/rex/init.lua
local dir = assert(package.path:match("^(.-)%?%.lua;"))
package.path = dir .. "plugins/rex-rails/lua/?.lua;"
  .. dir .. "plugins/rex-rails/lua/?/init.lua;"
  .. package.path

require("rex-rails").setup({})
```

Check the config and reload Rex:

```sh
rex config check
rex config reload
```

## Configuration

Defaults are shown below. Pass only the fields you want to change (in `opts` for Amber/lazy.rex or in `setup(...)` for manual installs).

```lua
require("rex-rails").setup({
  -- Editor for opening models, schema definitions, migrations, and gem directories.
  -- Defaults to $EDITOR / $VISUAL, falling back to nvim -> vim -> hx -> vi (cached).
  -- Supports flags (e.g. "code --wait", "nvim -u NONE") and GUI editors
  -- ("code", "code-insiders", "cursor", "zed", "subl") without leaving an extra split.
  editor = nil,

  -- Login shell used for bundle / rspec / rails commands (defaults to $SHELL or /bin/zsh).
  shell = nil,

  -- Shell flags passed before the command (defaults to { "-lc" }).
  -- macOS zsh note: zsh -lc reads ~/.zprofile, not ~/.zshrc. If rbenv/mise/asdf is
  -- initialized only in ~/.zshrc, move its setup to ~/.zprofile or set { "-ilc" }.
  shell_args = nil,

  -- Command prefix for Rails commands (defaults to bin/rails or "bundle exec rails").
  rails_cmd = nil,

  -- Command prefix for Bundler commands (defaults to bin/bundle or "bundle").
  bundle_cmd = nil,

  -- Command prefix for RSpec actions.
  rspec_cmd = "bundle exec rspec",

  -- Command prefix for diff-only RuboCop in Run Anything.
  rubocop_cmd = "bundle exec rubocop",

  -- Split orientation for RSpec, editors, and Run Anything panes: "horizontal" or "vertical".
  split_direction = "horizontal",

  -- Reuse an open frex Viewer pane ("Viewer") in the same Rex tab when present.
  frex_viewer = true,

  -- Optional per-project overrides keyed by path prefix or directory name (safe Docker / Compose support).
  -- projects = {
  --   ["~/src/docker-rails-app"] = {
  --     rails_cmd = "docker compose exec web bin/rails",
  --     bundle_cmd = "docker compose exec web bundle",
  --     rspec_cmd = "docker compose exec web bundle exec rspec",
  --     rubocop_cmd = "docker compose exec web bundle exec rubocop",
  --   },
  -- },

  -- Optional keybindings map: { [action_id] = "<rex key sequence>" }
  keybindings = {
    -- rails_schema = "ctrl+b>r>s",
    -- rails_schema_columns = "ctrl+b>r>c",
    -- rails_routes = "ctrl+b>r>u",
    -- rails_related = "ctrl+b>r>j",
    -- rails_migrations = "ctrl+b>r>m",
    -- rails_rspec_related = "ctrl+b>r>t",
    -- rails_rspec_file = "ctrl+b>r>p",
    -- rails_rspec_failed = "ctrl+b>r>f",
    -- rails_gem_source = "ctrl+b>r>g",
    -- rails_run = "ctrl+b>r>r",
  },
})
```

## Development

```sh
# Lua 5.1 unit tests + rex config check --json validation
./tests/run.sh

# Optionally benchmark against local Rails repos (colon-separated):
REX_RAILS_TEST_PROJECTS="/path/to/app1:/path/to/app2" ./tests/run.sh
```

See [CONTRIBUTING.md](CONTRIBUTING.md), [SECURITY.md](SECURITY.md), and [CHANGELOG.md](CHANGELOG.md). An agent skill for installation and troubleshooting is included at [skills/rex-rails/SKILL.md](skills/rex-rails/SKILL.md).

## License

MIT. See [LICENSE](LICENSE).

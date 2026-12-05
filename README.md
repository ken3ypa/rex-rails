<div align="center">

# rex-rails

**RubyMine-inspired Rails workbench for the [Rex](https://www.superlogical.com/rex) terminal workspace.**

*Zero Rails boot time · Pure Lua 5.1 · No `Gemfile` edits · Works across every local Rails repo & Git worktree*

[![CI](https://img.shields.io/github/actions/workflow/status/ken3ypa/rex-rails/ci.yml?branch=main&style=for-the-badge&label=CI)](https://github.com/ken3ypa/rex-rails/actions/workflows/ci.yml)
[![Lua 5.1](https://img.shields.io/badge/Lua-5.1-2C2D72?style=for-the-badge&logo=lua&logoColor=white)](https://www.superlogical.com/rex/docs/reference/lua)
[![License: MIT](https://img.shields.io/github/license/ken3ypa/rex-rails?style=for-the-badge)](LICENSE)

</div>

---

## Why `rex-rails`?

When developing Rails apps inside Rex with terminal editors and AI coding agents (Claude Code, Codex, Antigravity, etc.), the things you miss most from **RubyMine** or **VS Code Ruby extensions** are fast schema lookup, jumping into gem source code, running specs related to your diff, and launching everyday Rails tasks — without editing the team's `Gemfile` or waiting for `rails runner` to boot.

`rex-rails` brings those workflows straight into Rex's native Command Palette (`Cmd+Shift+P`) and split panes:

| RubyMine / VS Code feature | `rex-rails` action | How it works |
| --- | --- | --- |
| Database Schema / Structure tool | **`Rails: Schema Inspector…`** (`rails_schema`) | Parses `db/schema.rb` or `db/structure.sql` (MySQL & PostgreSQL) directly in Lua (~200ms even for 800+ tables) |
| `Cmd+Shift+T` Go to Spec / Test Runner | **`Rails: Run Related RSpec…`** (`rails_rspec_related`) | Maps `git status` changed files (`app/`, `lib/`, `spec/`) to matching specs (including controller → request specs) |
| Rerun Failed Tests | **`Rails: Rerun Failed RSpec`** (`rails_rspec_failed`) | Runs `bundle exec rspec --only-failures` in a persistent split pane |
| External Libraries / Bundler Open | **`Rails: Open Gem Source…`** (`rails_gem_source`) | Parses `Gemfile.lock`, resolves path via `bundle info --path`, opens in editor, shell, or [`leaf`](https://github.com/DeepanshuMishraa/leaf) |
| Run Anything (`Ctrl` × 2) | **`Rails: Run Anything…`** (`rails_run`) | Launches `rails c`, `rails routes -g`, `db:migrate*`, diff-only `rubocop`, or `bin/dev` in a split |

---

## Workflow at a Glance

```text
Focused Rex pane (inside any Rails repo or Git worktree)
   │
   ├─► Cmd+Shift+P → "Rails: Schema Inspector…"  (or ctrl+b > r > s)
   │     ├─ Fuzzy-search tables by name OR Japanese/English table comment
   │     └─ Pick a table:
   │           ├─ Open model (app/models/<singular>.rb) in $EDITOR
   │           ├─ Jump to exact line in db/schema.rb or db/structure.sql
   │           ├─ Preview schema read-only in leaf
   │           ├─ Copy Markdown table summary (ready to paste to a coding agent)
   │           └─ Browse columns (type, NOT NULL, default, comment), indexes & FKs
   │
   ├─► "Rails: Run Related RSpec…"  (or ctrl+b > r > t)
   │     └─ Detects modified files from git → runs matching spec(s) in a right split
   │
   ├─► "Rails: Open Gem Source…"  (or ctrl+b > r > g)
   │     └─ Fuzzy-search Gemfile.lock → open source in editor / shell / leaf (README)
   │
   └─► "Rails: Run Anything…"  (or ctrl+b > r > r)
         └─ rails c · routes -g · db:migrate:status · db:migrate · db:rollback · rubocop (diff) · bin/dev
```

### Schema Inspector Highlights

- **Both `db/schema.rb` and `db/structure.sql`**: supports Ruby ActiveRecord DSL, MySQL backtick DDL (`` CREATE TABLE `...` ``, `KEY`, `UNIQUE KEY`, `CONSTRAINT ... FOREIGN KEY`, `COMMENT '...'`), and PostgreSQL DDL (`CREATE TABLE public....`, `CREATE [UNIQUE] INDEX`).
- **Table & column comments**: surfaces both English and Japanese comments right in the picker subtitle.
- **Agent-friendly Markdown export**: copy a clean Markdown schema table (columns, types, nullability, defaults, comments, indexes, foreign keys) in one keystroke and paste it straight into your coding agent pane.
- **Worktree & agent-pane aware**: resolves the Rails root from OS-level foreground/child process `cwd` first (falling back to OSC 7 `pwd`), so it works even while a coding agent is running in the focused pane.

---

## Install

### With [Amber](https://github.com/rawnly/amber)

```lua
-- ~/.config/rex/init.lua
amber.setup({
  {
    "ken3ypa/rex-rails",
    opts = {
      keybindings = {
        rails_schema = "ctrl+b>r>s",
        rails_rspec_related = "ctrl+b>r>t",
        rails_rspec_failed = "ctrl+b>r>f",
        rails_gem_source = "ctrl+b>r>g",
        rails_run = "ctrl+b>r>r",
      },
    },
  },
})
```

### With [lazy.rex](https://github.com/TaterDoge/lazy.rex)

```lua
return {
  {
    "ken3ypa/rex-rails",
    opts = {
      keybindings = {
        rails_schema = "ctrl+b>r>s",
        rails_rspec_related = "ctrl+b>r>t",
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
    rails_rspec_related = "ctrl+b>r>t",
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
  -- Editor for opening models, schema definitions, and gem directories.
  -- Defaults to $EDITOR / $VISUAL, falling back to nvim -> vim -> hx -> vi.
  -- GUI editors "cursor" and "code" are also supported (opens via `-g file:line`
  -- without leaving an extra split pane behind).
  editor = nil,

  -- Login shell used for `bundle` / `rspec` / `rails` commands (defaults to $SHELL or /bin/zsh).
  shell = nil,

  -- Command prefix for RSpec actions.
  rspec_cmd = "bundle exec rspec",

  -- Split orientation for RSpec & Run Anything panes: "horizontal" (side-by-side) or "vertical".
  split_direction = "horizontal",

  -- Optional keybindings map: { [action_name] = "<rex key sequence>" }
  keybindings = {},
})
```

### Command Palette Keywords

Every action registers under the **`Rails`** category with search keywords, so you can trigger them with short queries in `Cmd+Shift+P`:

- `schema`, `schemainspector`, `table`, `db` → **Rails: Schema Inspector…**
- `rspec`, `spec`, `test` → **Rails: Run Related RSpec…**
- `failed`, `rerun` → **Rails: Rerun Failed RSpec (--only-failures)**
- `gem`, `bundle`, `gemfile` → **Rails: Open Gem Source…**
- `routes`, `migrate`, `console`, `rubocop` → **Rails: Run Anything…**

---

## Development & Testing

```sh
# Runs standalone Lua 5.1 unit tests + real `rex config check --json` verification
./tests/run.sh
```

## License

MIT

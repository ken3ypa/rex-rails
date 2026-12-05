# rex-rails

RubyMine-inspired Rails workbench for the [Rex](https://www.superlogical.com/rex) terminal workspace — zero Rails boot time, pure Lua 5.1, no `Gemfile` edits required.

Works across any local Rails repository and Git worktree from Rex's native Command Palette (`Cmd+Shift+P`) or custom keybindings.

## Features

- **`Rails: Schema Inspector…`** (`rails_schema`)
  - Parses `db/schema.rb` or `db/structure.sql` (MySQL backtick DDL & PostgreSQL DDL) directly in Lua in milliseconds — no Rails boot needed.
  - Fuzzy-search tables by name or table comment (`comment:` / `COMMENT '...'`), then inspect columns, types, `NOT NULL`, defaults, column comments, indexes, and foreign keys.
  - Jump straight to the corresponding model (`app/models/<singular>.rb`) or exact schema definition line in your editor (`$EDITOR`, `vim`, `nvim`, `hx`, `cursor`, `code`), preview in [`leaf`](https://github.com/DeepanshuMishraa/leaf), or copy a compact Markdown table summary to paste into an AI coding agent pane.
- **`Rails: Run Related RSpec…`** (`rails_rspec_related`)
  - Inspects `git status` changed files (`app/.../*.rb`, `lib/.../*.rb`, `spec/.../*_spec.rb`), resolves existing matching specs (including controller → request specs), and runs them in a split pane.
- **`Rails: Rerun Failed RSpec (--only-failures)`** (`rails_rspec_failed`)
  - Reruns only failed RSpec examples in a split pane.
- **`Rails: Open Gem Source…`** (`rails_gem_source`)
  - Parses `Gemfile.lock` instantly, resolves the installed path via `bundle info --path <gem>`, and opens it in your editor, a shell split, or `leaf` (for the gem's README).
- **`Rails: Run Anything…`** (`rails_run`)
  - Quick launcher for `bin/rails console`, `bin/rails routes -g <pattern>`, `db:migrate:status`, `db:migrate`, `db:rollback`, `rubocop` on changed Ruby files, and `bin/dev`.

---

## Install

### With [Amber](https://github.com/rawnly/amber)

```lua
-- ~/.config/rex/init.lua
amber.setup({
  {
    "ken3ypa/rex-rails",
    opts = {
      -- Optional: override auto-detected $EDITOR ("vim", "nvim", "hx", "cursor", "code")
      -- editor = "vim",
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

Validate and reload:

```sh
rex config check
rex config reload
```

---

## Options

```lua
require("rex-rails").setup({
  -- Editor used to open models, schema definitions, and gem directories.
  -- Defaults to $EDITOR / $VISUAL, falling back to nvim -> vim -> hx -> vi.
  -- Also supports "cursor" and "code" (opens directly via `-g file:line`).
  editor = nil,

  -- Login shell used for `bundle` / `rspec` / `rails` commands (defaults to $SHELL or /bin/zsh).
  shell = nil,

  -- Command prefix for RSpec actions (default: "bundle exec rspec").
  rspec_cmd = "bundle exec rspec",

  -- Split orientation for RSpec / Run Anything panes: "horizontal" (default) or "vertical".
  split_direction = "horizontal",

  -- Optional keybindings map: { [action_name] = "<rex key sequence>" }
  keybindings = {},
})
```

## Development & Verification

```sh
./tests/run.sh
```

## License

MIT

# rex-rails

RubyMine-inspired Rails workbench for the [Rex](https://www.superlogical.com/rex) terminal workspace — zero Rails boot time, pure Lua 5.1, no `Gemfile` edits required.

## Command Palette Actions (`Cmd+Shift+P`)

- **`Rails: Schema Inspector…`** (`rails_schema`) — Parses `db/schema.rb` or `db/structure.sql` (MySQL & PostgreSQL) in milliseconds. Fuzzy-search tables (with Japanese/English comments), inspect columns/types/indexes/foreign keys, jump to the model or exact DDL line, or copy a Markdown table summary for an AI coding agent.
- **`Rails: Run Related RSpec…`** (`rails_rspec_related`) — Maps `git status` changed files (`app/.../*.rb`, `lib/.../*.rb`, `spec/.../*_spec.rb`) to matching specs and runs them in a split pane.
- **`Rails: Rerun Failed RSpec (--only-failures)`** (`rails_rspec_failed`) — Reruns only failed examples in a split pane.
- **`Rails: Open Gem Source…`** (`rails_gem_source`) — Parses `Gemfile.lock`, resolves the gem directory via `bundle info --path`, and opens it in your editor, shell, or `leaf`.
- **`Rails: Run Anything…`** (`rails_run`) — Quick launcher for `bin/rails console`, `rails routes -g`, `db:migrate:status`, `db:migrate`, `db:rollback`, `rubocop` (changed files), and `bin/dev`.

## Setup (`~/.config/rex/init.lua`)

```lua
local rails_lua = "~/.config/rex/plugins/rex-rails/lua"
package.path = rails_lua .. "/?.lua;" .. rails_lua .. "/?/init.lua;" .. package.path

require("rex-rails").setup({
  editor = "nvim",
  keybindings = {
    rails_schema = "ctrl+b>r>s",
    rails_rspec_related = "ctrl+b>r>t",
    rails_rspec_failed = "ctrl+b>r>f",
    rails_gem_source = "ctrl+b>r>g",
    rails_run = "ctrl+b>r>r",
  },
})
```

## Verify

```sh
./tests/run.sh
```

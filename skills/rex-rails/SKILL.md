---
name: rex-rails
description: Install, configure, customize, or troubleshoot the rex-rails plugin in Rex (`~/.config/rex/init.lua`). Use when setting up rex-rails with Amber, lazy.rex, or manual installation, configuring keybindings/editor/shell_args for rbenv/mise/asdf, or diagnosing why rex-rails actions cannot find a Rails root or Ruby shims.
---

# rex-rails Setup & Troubleshooting Skill

`rex-rails` is a pure Lua 5.1 plugin for the [Rex](https://www.superlogical.com/rex) terminal workspace that provides zero-boot Rails schema inspection, column search, related-file navigation, migration status/runner, related RSpec execution, `Gemfile.lock` gem source browsing, and Run Anything from Rex's Command Palette (`Cmd+Shift+P`).

## 1. Detect Existing Rex Configuration

Before editing `~/.config/rex/init.lua`, inspect how plugins are currently loaded:

```sh
ls -la ~/.config/rex/
cat ~/.config/rex/init.lua
```

Choose the matching install snippet:
- **Amber** (`amber.setup({ ... })`): add `{ "ken3ypa/rex-rails", opts = { ... } }`.
- **lazy.rex**: return `{ "ken3ypa/rex-rails", opts = { ... } }` from a plugin spec file.
- **Manual**: clone into `~/.config/rex/plugins/rex-rails`, prepend `plugins/rex-rails/lua/?.lua` and `plugins/rex-rails/lua/?/init.lua` to `package.path`, and call `require("rex-rails").setup({ ... })`.

## 2. Recommended Configuration

```lua
opts = {
  -- Optional: defaults to $EDITOR / $VISUAL, falling back to nvim -> vim -> hx -> vi.
  -- Supports flags ("code --wait") and GUI editors ("code", "cursor", "zed", "subl").
  -- editor = "nvim",

  -- Optional: split direction for RSpec / editor / Run Anything panes ("horizontal" | "vertical")
  -- split_direction = "horizontal",

  -- Optional: keybindings (all actions are always available via Cmd+Shift+P under "Rails")
  keybindings = {
    rails_schema = "ctrl+b>r>s",
    rails_schema_columns = "ctrl+b>r>c",
    rails_routes = "ctrl+b>r>u",
    rails_related = "ctrl+b>r>j",
    rails_migrations = "ctrl+b>r>m",
    rails_rspec_related = "ctrl+b>r>t",
    rails_rspec_file = "ctrl+b>r>p",
    rails_rspec_failed = "ctrl+b>r>f",
    rails_gem_source = "ctrl+b>r>g",
    rails_run = "ctrl+b>r>r",
  },
}
```

## 3. Validate and Reload

Always verify config syntax before reloading Rex:

```sh
rex config check
rex config reload
```

## 4. Common Troubleshooting

| Symptom | Cause | Fix |
| --- | --- | --- |
| `bundle: command not found` or wrong Ruby version in split panes | `zsh -lc` reads `~/.zprofile`, not `~/.zshrc` (where `mise`/`rbenv`/`asdf` may be initialized) | Move shims init to `~/.zprofile` or pass `shell_args = { "-ilc" }` in `opts` |
| Schema Inspector reports no schema found | Neither `db/schema.rb` nor `db/structure.sql` exists in the detected Rails root | Check focused pane `cwd` is inside a Rails app / worktree with `db/` |
| GUI editor leaves an empty terminal split | Editor binary name not recognized as GUI (`code`, `code-insiders`, `cursor`, `zed`, `subl`) | Use one of the recognized binaries or wrap in a terminal editor |
| `rex config check` fails with Lua error | Lua 5.2+ syntax or missing `package.path` entry | Ensure `plugins/rex-rails/lua/?/init.lua` is in `package.path` |
| Project runs Rails/RSpec inside Docker Compose | Default `bin/rails` / `bundle exec rspec` runs on host | Configure `projects = { ["~/path/to/app"] = { rails_cmd = "docker compose exec web bin/rails", bundle_cmd = "docker compose exec web bundle", rspec_cmd = "docker compose exec web bundle exec rspec" } }` in `opts` |

# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.2.1] - 2026-12-06

### Changed
- Improved picker scannability across Schema Inspector, Migrations, and Routes: kept only primary jump actions at the top so columns, migrations, and routes appear immediately, moved utility/export actions (`Reload`, `Refresh`, `Copy Markdown`, `db:migrate:status`, `Back`) to the bottom (still instantly filterable by typing), and unified relation labels with `→` (parent) and `←` (child) arrows.

## [0.2.0] - 2026-12-06

### Added
- On-demand Model inspector (`lua/rex-rails/model.lua`): displays Rails 6/7/8 `enum` mappings inline on columns in Schema Inspector, enables table jumps across `belongs_to`/`has_many`/`has_one` associations even without DB foreign keys, and enriches Markdown export.
- Branch migration detection (`[BRANCH]`) and confirmed newest-first `Rollback N branch migration(s)` action in `Rails: Migrations…`.
- Failed RSpec example picker in `Rails: Rerun Failed RSpec` combining Rex `rspec*` pane scrollback capture (`format`/`blob_read`) and `.rspec_status` / `spec/examples.txt` to rerun a single example or jump straight to its failing line.
- `Rails: Search Routes…` (`rails_routes`): caches `rails routes` output by `config/routes*` content fingerprint and jumps directly to the controller's `def <action>` line or runs matching specs.
- Docker and multi-project command overrides via `rails_cmd`, `bundle_cmd`, and `projects = { [path_or_name] = { ... } }` in `setup()`.
- Substring pre-filter (`Filter all N items…`) and visible truncation count (`[showing 2000/N]`) whenever picker lists exceed the 2,000-item display cap.
- Manual `Reload schema (clear cache)` action in Schema Inspector and `Run db:migrate:status (exact DB check)` shortcut in Migrations.
- Monorepo support via `git rev-parse --show-prefix` for working-tree/branch-diff RSpec detection and diff-only RuboCop.
- Active root indicator (`[<repo>]` / `[<repo> · sibling]`) in picker titles so sibling-pane fallback is always explicit.
- Lua 5.1 syntax check (`luac5.1 -p`) in CI and UI-layer mock tests covering truncation filtering, FK/Esc navigation, and custom commands.

### Changed
- Split `lua/rex-rails/init.lua` into modular `lua/rex-rails/ui/*.lua` files while keeping `require("rex-rails").setup(...)` and module exports backward compatible.
- Sped up table migration lookup (`migrations.find_for_table`) with `grep -rFl` candidate narrowing when running inside Rex, and pruned `.git`/`node_modules`/`tmp`/`log` in `project.list_files`.
- Deferred schema loading in `Rails: Jump to Related…` until after a source file is selected.

### Fixed
- Schema cache invalidation on equal-length edits in the middle of `db/schema.rb` or `db/structure.sql` (full-content fingerprint up to 8 MB).
- Composite primary keys (`primary_key: [...]`), multi-line `create_table` / column definitions, `t.timestamps`, and braces inside lambda string defaults in `db/schema.rb`.
- Case-insensitive DDL parsing, multi-constraint `ALTER TABLE` statements, inline `CONSTRAINT ... PRIMARY KEY/UNIQUE`, and MySQL `UNIQUE KEY` index naming in `db/structure.sql`.
- Arbitrary numeric migration versions in multi-line `structure.sql` `INSERT` statements, shell quoting in standalone `migrations.lua` fallback, and clearer `schema.rb` max-version status wording.
- `frex` Viewer detection now restricts matches to terminal blocks and caches failed socket deliveries for 30s to avoid spawning `python3` repeatedly on unrelated `Viewer` panes.
- Custom `rubocop_cmd` now renders accurately in `Rails: Run Anything…` subtitle.

## [0.1.0] - 2026-12-06

### Added
- Fallback Rails root resolution across `proc.ancestors` and sibling terminal panes in the same Rex tab (works even when focused on a gem pane, `leaf`, or `frex`).
- Automatic pane reuse for `rails c` / `bin/dev` (focuses existing pane in the same tab), RSpec pane replacement (replaces previous `rspec` pane in-place instead of spawning extra splits), and optional `frex` `Viewer` integration (`frex_viewer = true` by default).
- Workflow demo GIF (`assets/demo.gif`) in README.
- Bundled agent skill (`skills/rex-rails/SKILL.md`) for automated installation and troubleshooting.
- Hardened GitHub Actions CI (`actionlint`, `zizmor`, SHA-pinned actions), tag-driven `release.yml`, Dependabot, and Issue/PR templates.
- `Rails: Search Columns…` (`rails_schema_columns`) cross-table column & comment search.
- `Rails: Jump to Related…` (`rails_related`) navigator across Model, Controller, Specs, Factory, Serializer/Policy/Form, Views, and Schema.
- `Rails: Migrations…` (`rails_migrations`) picker with zero-boot `[PENDING]` detection and `migrate:up/down/redo` actions.
- Branch-diff (`main...HEAD`) RSpec detection, `Rails: Run RSpec File…`, `Rails: Rerun Failed RSpec`, and last-command rerun.
- `Rails: Schema Inspector…` supporting `db/schema.rb`, MySQL/PostgreSQL `db/structure.sql`, multi-DB schemas, bidirectional FK traversal, `leaf` read-only preview, and Markdown export for AI agents.
- `Rails: Open Gem Source…` (`Gemfile.lock` parser + cached `bundle info --path`) and `Rails: Run Anything…`.
- Worktree and coding-agent pane awareness (prefers OS-level foreground/child process `cwd` over OSC 7 `pwd`).
- Auto-detection of `$EDITOR` / `$VISUAL` and GUI editors (`code`, `cursor`, `zed`, `subl`).

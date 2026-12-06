# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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

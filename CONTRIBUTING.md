# Contributing to `rex-rails`

Thank you for your interest in contributing to `rex-rails`!

## Design Principles

- **Pure Lua 5.1**: Rex embeds Lua 5.1. Avoid Lua 5.2+ features (`goto`, `//`, `table.pack`, bitwise operators) and external LuaRocks dependencies.
- **Zero Rails boot time**: Prefer static parsing (`db/schema.rb`, `db/structure.sql`, `Gemfile.lock`, `db/migrate/*.rb`, `git status` / `git diff`) over booting Rails.
- **No `Gemfile` edits**: Everything should work in any local Rails repository or Git worktree out of the box.

## Local Development & Testing

Run the standalone Lua 5.1 unit suite and Rex configuration check:

```sh
./tests/run.sh
```

Optionally benchmark and validate schema parsing against your own local Rails projects (colon-separated):

```sh
REX_RAILS_TEST_PROJECTS="/path/to/app1:/path/to/app2" ./tests/run.sh
```

If you have Rex installed locally, reload after edits:

```sh
rex config check
rex config reload
```

## Pull Requests

1. Keep PRs focused on a single bug fix or feature.
2. Add or update unit tests in `tests/unit.lua` for parser, mapping, or command-building changes.
3. Update `README.md` and `CHANGELOG.md` (`[Unreleased]`) when adding or changing user-facing behavior.
4. Ensure `./tests/run.sh` passes before opening the PR.

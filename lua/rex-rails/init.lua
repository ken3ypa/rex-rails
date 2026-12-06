local gems = require("rex-rails.gems")
local migrations = require("rex-rails.migrations")
local model = require("rex-rails.model")
local project = require("rex-rails.project")
local related = require("rex-rails.related")
local routes = require("rex-rails.routes")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")
local schema = require("rex-rails.schema")

local ui_common = require("rex-rails.ui.common")
local ui_gems = require("rex-rails.ui.gems")
local ui_migrations = require("rex-rails.ui.migrations")
local ui_related = require("rex-rails.ui.related")
local ui_routes = require("rex-rails.ui.routes")
local ui_rspec = require("rex-rails.ui.rspec")
local ui_run = require("rex-rails.ui.run")
local ui_schema = require("rex-rails.ui.schema")

local M = {
  project = project,
  schema = schema,
  model = model,
  routes = routes,
  gems = gems,
  rspec = rspec,
  migrations = migrations,
  related = related,
  runner = runner,
  ui = {
    common = ui_common,
    schema = ui_schema,
    routes = ui_routes,
    rspec = ui_rspec,
    related = ui_related,
    migrations = ui_migrations,
    gems = ui_gems,
    run = ui_run,
  },
}

---Register rex-rails Command Palette actions (and optional keybindings) in Rex's `init.lua`.
---@param opts? { editor?: string, frex_viewer?: boolean, shell?: string, shell_args?: string[], rails_cmd?: string, bundle_cmd?: string, rspec_cmd?: string, rubocop_cmd?: string, split_direction?: string, projects?: table<string, table>, keybindings?: table<string, string> }
function M.setup(opts, _ctx)
  opts = opts or {}

  rex.action({
    name = "rails_schema",
    title = "Rails: Schema Inspector…",
    category = "Rails",
    description = "Search tables, columns, indexes, foreign keys, and reverse refs in db/schema.rb or db/structure.sql",
    keywords = "schema schemainspector db table column structure.sql schema.rb rails",
    run = function(ctx) ui_schema.action_schema(ctx, opts) end,
  })

  rex.action({
    name = "rails_schema_columns",
    title = "Rails: Search Columns…",
    category = "Rails",
    description = "Search columns and comments across every table in the schema and jump straight into the table inspector",
    keywords = "column columns schema db field search rails",
    run = function(ctx) ui_schema.action_schema_columns(ctx, opts) end,
  })

  rex.action({
    name = "rails_rspec_related",
    title = "Rails: Run Related RSpec…",
    category = "Rails",
    description = "Map working-tree or branch-diff git files to matching RSpec files and run them in a split pane",
    keywords = "rspec test spec related branch rails",
    run = function(ctx) ui_rspec.action_rspec_related(ctx, opts) end,
  })

  rex.action({
    name = "rails_rspec_file",
    title = "Rails: Run RSpec File…",
    category = "Rails",
    description = "Fuzzy-search all spec/**/*_spec.rb files (or rerun last RSpec) in a split pane",
    keywords = "rspec test spec file search run rails",
    run = function(ctx) ui_rspec.action_rspec_file(ctx, opts) end,
  })

  rex.action({
    name = "rails_rspec_failed",
    title = "Rails: Rerun Failed RSpec (--only-failures)",
    category = "Rails",
    description = "Rerun failed RSpec examples with --only-failures in a split pane",
    keywords = "rspec failed rerun test rails",
    run = function(ctx) ui_rspec.action_rspec_failed(ctx, opts) end,
  })

  rex.action({
    name = "rails_related",
    title = "Rails: Jump to Related…",
    category = "Rails",
    description = "Navigate between Model, Controller, Specs, Factory, Views, and Schema for any Rails file",
    keywords = "related jump goto model controller factory view spec rails",
    run = function(ctx) ui_related.action_related(ctx, opts) end,
  })

  rex.action({
    name = "rails_migrations",
    title = "Rails: Migrations…",
    category = "Rails",
    description = "Browse db/migrate files with zero-boot pending detection and run migrate up/down/redo",
    keywords = "migration migrate pending db schema version rails",
    run = function(ctx) ui_migrations.action_migrations(ctx, opts) end,
  })

  rex.action({
    name = "rails_gem_source",
    title = "Rails: Open Gem Source…",
    category = "Rails",
    description = "Search Gemfile.lock and open a gem's source directory in editor, shell, or leaf",
    keywords = "gem bundle gemfile source rails",
    run = function(ctx) ui_gems.action_gem_source(ctx, opts) end,
  })

  rex.action({
    name = "rails_routes",
    title = "Rails: Search Routes…",
    category = "Rails",
    description = "Fuzzy-search cached rails routes output and jump directly to controller action definitions or run matching specs",
    keywords = "routes route url endpoint controller action path rails",
    run = function(ctx) ui_routes.action_routes(ctx, opts) end,
  })

  rex.action({
    name = "rails_run",
    title = "Rails: Run Anything…",
    category = "Rails",
    description = "Quick launcher for rails console, routes, migrations, db:test:prepare, rubocop, and bin/dev",
    keywords = "rails console routes migrate rubocop run",
    run = function(ctx) ui_run.action_run_anything(ctx, opts) end,
  })

  if type(opts.keybindings) == "table" then
    for action_name, key in pairs(opts.keybindings) do
      if type(key) == "string" and key ~= "" then
        rex.bind(key, action_name)
      end
    end
  end
end

return M

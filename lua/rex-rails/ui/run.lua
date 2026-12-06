local project = require("rex-rails.project")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")
local common = require("rex-rails.ui.common")

local M = {}

function M.action_run_anything(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Run Anything", err)
    return
  end
  opts = common.resolve_opts(opts, root)

  local rails_bin = common.rails_bin_for(root, opts)
  local rspec_cmd = common.get_rspec_cmd(opts, root)
  local rubocop_cmd = common.get_rubocop_cmd(opts, root)
  local items = {
    { id = "console", title = "Rails Console", subtitle = rails_bin .. " console", icon = "terminal", detail = "repl" },
    { id = "routes_grep", title = "Search Routes (grep)…", subtitle = rails_bin .. " routes -g <pattern>", icon = "globe", detail = "routes" },
    { id = "migrate_status", title = "DB Migrate Status", subtitle = rails_bin .. " db:migrate:status", icon = "database", detail = "db" },
    { id = "migrate", title = "DB Migrate", subtitle = rails_bin .. " db:migrate", icon = "database", detail = "db" },
    { id = "rollback", title = "DB Rollback (1 step)", subtitle = rails_bin .. " db:rollback", icon = "database", detail = "db" },
    { id = "test_prepare", title = "DB Test Prepare", subtitle = rails_bin .. " db:test:prepare", icon = "database", detail = "db" },
    { id = "rspec_failed", title = "RSpec (--only-failures)", subtitle = rspec_cmd .. " --only-failures", icon = "code", detail = "test" },
    { id = "rubocop_changed", title = "RuboCop (changed Ruby files)", subtitle = rubocop_cmd .. " on git modified .rb files", icon = "code", detail = "lint" },
  }
  if project.file_exists(root .. "/bin/dev") then
    items[#items + 1] = { id = "bin_dev", title = "Start Dev Server (bin/dev)", subtitle = "bin/dev", icon = "server", detail = "dev" }
  end

  local picked = rex.ui.pick({
    title = "Rails: Run Anything" .. common.root_suffix(root, from_sibling),
    placeholder = "Pick a Rails task...",
    items = items,
  })
  if not picked then
    return
  end

  local cmd, label, keep_open, reuse_label = nil, picked, true, false
  if picked == "console" then
    cmd, label, keep_open, reuse_label = rails_bin .. " console", "rails c", false, true
  elseif picked == "routes_grep" then
    local q = rex.ui.input({
      title = "Rails Routes Filter (-g)",
      placeholder = "e.g. orders or users#show (leave empty for all)",
      confirm = "Run rails routes",
    })
    if q == nil then
      return
    end
    cmd = q ~= "" and (rails_bin .. " routes -g " .. runner.shell_quote(q)) or (rails_bin .. " routes")
    label = "rails routes"
  elseif picked == "migrate_status" then
    cmd, label = rails_bin .. " db:migrate:status", "db:migrate:status"
  elseif picked == "migrate" then
    cmd, label = rails_bin .. " db:migrate", "db:migrate"
  elseif picked == "rollback" then
    cmd, label = rails_bin .. " db:rollback", "db:rollback"
  elseif picked == "test_prepare" then
    cmd, label = rails_bin .. " db:test:prepare", "db:test:prepare"
  elseif picked == "rspec_failed" then
    common.run_rspec_command(ctx, root, rspec_cmd .. " --only-failures", "rspec --only-failures", opts)
    return
  elseif picked == "rubocop_changed" then
    local rb_files, rb_err = rspec.find_changed_ruby_files(root)
    if rb_err then
      common.notify_error("Rails: RuboCop", rb_err)
      return
    end
    if #rb_files == 0 then
      common.notify_error("Rails: RuboCop", "No modified or untracked .rb files in working tree.")
      return
    end
    local quoted = {}
    for i = 1, #rb_files do
      quoted[i] = runner.shell_quote(rb_files[i])
    end
    cmd = rubocop_cmd .. " " .. table.concat(quoted, " ")
    label = "rubocop (" .. tostring(#rb_files) .. ")"
  elseif picked == "bin_dev" then
    cmd, label, keep_open, reuse_label = "bin/dev", "bin/dev", false, true
  end

  if cmd then
    common.open_split(ctx, root, opts, {
      cmd = cmd,
      label = label,
      keep_open = keep_open,
      reuse_label = reuse_label,
    })
  end
end

return M

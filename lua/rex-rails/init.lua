local gems = require("rex-rails.gems")
local project = require("rex-rails.project")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")
local schema = require("rex-rails.schema")

local M = {
  project = project,
  schema = schema,
  gems = gems,
  rspec = rspec,
  runner = runner,
}

local MAX_PICK_ITEMS = 2000

local function cap_items(items)
  if #items <= MAX_PICK_ITEMS then
    return items
  end
  local out = {}
  for i = 1, MAX_PICK_ITEMS do
    out[i] = items[i]
  end
  return out
end

local function notify_error(title, msg)
  rex.ui.pick({
    title = title,
    placeholder = "Press Escape to close",
    items = {
      { id = "err", title = msg, icon = "gear" },
    },
  })
end

local function inspect_table(ctx, root, tbl, opts)
  local items = {}

  local editor_label = opts.editor or os.getenv("EDITOR") or "vim"
  local models = project.model_candidates(root, tbl.name)
  for i = 1, #models do
    local rel = models[i]:sub(#root + 2)
    items[#items + 1] = {
      id = "model:" .. models[i],
      title = "Open model: " .. rel,
      subtitle = "Opens in a split pane with " .. editor_label,
      icon = "code",
      detail = "model",
    }
  end

  local rel_source = tbl.source:sub(#root + 2)
  items[#items + 1] = {
    id = "open_schema",
    title = string.format("Open %s:%d (%s)", rel_source, tbl.line or 1, editor_label),
    subtitle = "Jump directly to the table definition in a split pane",
    icon = "document",
    detail = "editor",
  }
  items[#items + 1] = {
    id = "open_schema_leaf",
    title = string.format("Preview %s in leaf", rel_source),
    subtitle = "Open schema file read-only in a leaf pane",
    icon = "document",
    detail = "leaf",
  }
  items[#items + 1] = {
    id = "copy_md",
    title = "Copy Markdown table summary (for AI agent / notes)",
    subtitle = string.format("%d columns, %d indexes, %d FKs", #tbl.columns, #tbl.indexes, #tbl.foreign_keys),
    icon = "database",
    detail = "copy",
  }

  for i = 1, #tbl.columns do
    local c = tbl.columns[i]
    local flags = {}
    if not c.nullable then
      flags[#flags + 1] = "NOT NULL"
    end
    if c.default then
      flags[#flags + 1] = "default=" .. c.default
    end
    if c.comment and c.comment ~= "" then
      flags[#flags + 1] = c.comment
    end
    items[#items + 1] = {
      id = "col:" .. c.name,
      title = c.name,
      subtitle = #flags > 0 and table.concat(flags, " · ") or "(nullable)",
      icon = "tag",
      detail = c.type,
    }
  end

  for i = 1, #tbl.indexes do
    local idx = tbl.indexes[i]
    items[#items + 1] = {
      id = "idx:" .. idx.name .. ":" .. i,
      title = "INDEX " .. idx.name,
      subtitle = "(" .. table.concat(idx.columns, ", ") .. ")",
      icon = "star",
      detail = idx.unique and "UNIQUE" or "index",
    }
  end

  for i = 1, #tbl.foreign_keys do
    local fk = tbl.foreign_keys[i]
    items[#items + 1] = {
      id = "fk:" .. i,
      title = "FK " .. (fk.column or "?") .. " -> " .. fk.to_table,
      subtitle = "References table `" .. fk.to_table .. "`",
      icon = "link",
      detail = "FK",
    }
  end

  local title = "Schema: " .. tbl.name
  if tbl.comment and tbl.comment ~= "" then
    title = title .. " (" .. tbl.comment .. ")"
  end

  local choice = rex.ui.pick({
    title = title,
    placeholder = "Filter columns, indexes, or pick an action...",
    items = cap_items(items),
  })
  if not choice then
    return
  end

  if choice == "open_schema" then
    runner.open_file(ctx, {
      cwd = root,
      file = tbl.source,
      line = tbl.line,
      editor = opts.editor,
      shell = opts.shell,
    })
  elseif choice == "open_schema_leaf" then
    runner.open_file(ctx, {
      cwd = root,
      file = tbl.source,
      mode = "leaf",
      shell = opts.shell,
    })
  elseif choice == "copy_md" then
    local md = schema.format_markdown(tbl)
    local copied, tool = runner.copy_to_clipboard(md)
    if copied then
      rex.ui.pick({
        title = "Copied `" .. tbl.name .. "` schema via " .. tool,
        items = { { id = "ok", title = "Ready to paste into your agent pane", icon = "database" } },
      })
    end
  elseif choice:sub(1, 6) == "model:" then
    runner.open_file(ctx, {
      cwd = root,
      file = choice:sub(7),
      editor = opts.editor,
      shell = opts.shell,
    })
  elseif choice:sub(1, 4) == "col:" then
    runner.copy_to_clipboard(choice:sub(5))
  end
end

local function action_schema(ctx, opts)
  local root, _, err = project.current_rails_root(ctx and ctx.block_id)
  if not root then
    notify_error("Rails: Schema Inspector", err)
    return
  end

  local tables, source_path, load_err = schema.load(root)
  if not tables then
    notify_error("Rails: Schema Inspector", load_err)
    return
  end

  local by_name = {}
  local items = {}
  for i = 1, #tables do
    local t = tables[i]
    by_name[t.name] = t
    local subtitle = string.format("%d cols · %d idx", #t.columns, #t.indexes)
    if t.comment and t.comment ~= "" then
      subtitle = t.comment .. "  (" .. subtitle .. ")"
    end
    items[#items + 1] = {
      id = t.name,
      title = t.name,
      subtitle = subtitle,
      icon = "database",
      detail = "L" .. tostring(t.line),
    }
  end

  local source_base = source_path:match("([^/]+)$") or source_path
  local picked = rex.ui.pick({
    title = string.format("Rails Schema: %d tables (%s)", #tables, source_base),
    placeholder = "Filter tables by name or comment...",
    items = cap_items(items),
  })
  if picked and by_name[picked] then
    inspect_table(ctx, root, by_name[picked], opts)
  end
end

local function action_rspec_related(ctx, opts)
  local root, _, err = project.current_rails_root(ctx and ctx.block_id)
  if not root then
    notify_error("Rails: Run Related RSpec", err)
    return
  end

  local specs, changed, git_err = rspec.find_related_specs(root)
  if git_err then
    notify_error("Rails: Run Related RSpec", git_err)
    return
  end

  local items = {}
  if #specs > 0 then
    items[#items + 1] = {
      id = "__all__",
      title = string.format("Run all %d related spec(s)", #specs),
      subtitle = table.concat(specs, ", "),
      icon = "terminal",
      detail = "all",
    }
  end
  items[#items + 1] = {
    id = "__failed__",
    title = "Rerun failed specs (--only-failures)",
    subtitle = "bundle exec rspec --only-failures",
    icon = "clock",
    detail = "failed",
  }
  for i = 1, #specs do
    items[#items + 1] = {
      id = specs[i],
      title = specs[i],
      subtitle = "bundle exec rspec " .. specs[i],
      icon = "code",
      detail = "spec",
    }
  end

  local title = #specs > 0
    and string.format("Rails RSpec (%d related from %d changed files)", #specs, #changed)
    or string.format("Rails RSpec (no related specs for %d changed files)", #changed)

  local picked = rex.ui.pick({
    title = title,
    placeholder = "Pick spec(s) to run in a split pane...",
    items = items,
  })
  if not picked then
    return
  end

  local rspec_cmd = opts.rspec_cmd or "bundle exec rspec"
  local cmd
  local label
  if picked == "__all__" then
    local quoted = {}
    for i = 1, #specs do
      quoted[i] = runner.shell_quote(specs[i])
    end
    cmd = rspec_cmd .. " " .. table.concat(quoted, " ")
    label = "rspec (" .. tostring(#specs) .. ")"
  elseif picked == "__failed__" then
    cmd = rspec_cmd .. " --only-failures"
    label = "rspec --only-failures"
  else
    cmd = rspec_cmd .. " " .. runner.shell_quote(picked)
    label = picked:match("([^/]+)$") or "rspec"
  end

  runner.open_split(ctx, {
    cwd = root,
    cmd = cmd,
    label = label,
    direction = opts.split_direction or "horizontal",
    side = "after",
    focus = true,
    keep_open = true,
    shell = opts.shell,
  })
end

local function action_rspec_failed(ctx, opts)
  local root, _, err = project.current_rails_root(ctx and ctx.block_id)
  if not root then
    notify_error("Rails: Rerun Failed RSpec", err)
    return
  end
  local rspec_cmd = opts.rspec_cmd or "bundle exec rspec"
  runner.open_split(ctx, {
    cwd = root,
    cmd = rspec_cmd .. " --only-failures",
    label = "rspec --only-failures",
    direction = opts.split_direction or "horizontal",
    side = "after",
    focus = true,
    keep_open = true,
    shell = opts.shell,
  })
end

local function action_gem_source(ctx, opts)
  local root, _, err = project.current_rails_root(ctx and ctx.block_id)
  if not root then
    notify_error("Rails: Open Gem Source", err)
    return
  end

  local list, lock_err = gems.parse_gemfile_lock(root)
  if not list then
    notify_error("Rails: Open Gem Source", lock_err)
    return
  end

  local items = {}
  for i = 1, #list do
    local g = list[i]
    items[#items + 1] = {
      id = g.name,
      title = g.name,
      subtitle = "v" .. g.version,
      icon = "package",
      detail = g.version,
    }
  end

  local gem_name = rex.ui.pick({
    title = string.format("Rails Gems: %d locked in Gemfile.lock", #list),
    placeholder = "Filter gems...",
    items = cap_items(items),
  })
  if not gem_name then
    return
  end

  local gem_path, path_err = gems.resolve_gem_path(root, gem_name, opts)
  if not gem_path then
    notify_error("Rails: Open Gem Source (" .. gem_name .. ")", path_err)
    return
  end

  local open_items = {
    { id = "editor", title = "Open in editor (" .. (opts.editor or os.getenv("EDITOR") or "vim") .. ")", subtitle = gem_path, icon = "code" },
    { id = "shell", title = "Open shell in gem directory", subtitle = gem_path, icon = "terminal" },
    { id = "copy", title = "Copy gem path to clipboard", subtitle = gem_path, icon = "folder" },
  }
  for _, readme in ipairs({ "README.md", "README.rdoc", "README" }) do
    if project.file_exists(gem_path .. "/" .. readme) then
      open_items[#open_items + 1] = {
        id = "leaf:" .. gem_path .. "/" .. readme,
        title = "Read " .. readme .. " in leaf",
        subtitle = gem_path .. "/" .. readme,
        icon = "document",
      }
      break
    end
  end

  local action = rex.ui.pick({
    title = "Gem: " .. gem_name,
    placeholder = "Choose how to open...",
    items = open_items,
  })
  if not action then
    return
  end

  if action == "editor" then
    runner.open_file(ctx, { cwd = gem_path, file = gem_path, editor = opts.editor, shell = opts.shell })
  elseif action == "shell" then
    runner.open_split(ctx, { cwd = gem_path, label = gem_name, focus = true, shell = opts.shell })
  elseif action == "copy" then
    runner.copy_to_clipboard(gem_path)
  elseif action:sub(1, 5) == "leaf:" then
    runner.open_file(ctx, { cwd = gem_path, file = action:sub(6), mode = "leaf", shell = opts.shell })
  end
end

local function action_run_anything(ctx, opts)
  local root, _, err = project.current_rails_root(ctx and ctx.block_id)
  if not root then
    notify_error("Rails: Run Anything", err)
    return
  end

  local rails_bin = project.file_exists(root .. "/bin/rails") and "bin/rails" or "bundle exec rails"
  local items = {
    { id = "console", title = "Rails Console", subtitle = rails_bin .. " console", icon = "terminal", detail = "repl" },
    { id = "routes_grep", title = "Search Routes (grep)…", subtitle = rails_bin .. " routes -g <pattern>", icon = "globe", detail = "routes" },
    { id = "migrate_status", title = "DB Migrate Status", subtitle = rails_bin .. " db:migrate:status", icon = "database", detail = "db" },
    { id = "migrate", title = "DB Migrate", subtitle = rails_bin .. " db:migrate", icon = "database", detail = "db" },
    { id = "rollback", title = "DB Rollback (1 step)", subtitle = rails_bin .. " db:rollback", icon = "database", detail = "db" },
    { id = "rspec_failed", title = "RSpec (--only-failures)", subtitle = "bundle exec rspec --only-failures", icon = "code", detail = "test" },
    { id = "rubocop_changed", title = "RuboCop (changed Ruby files)", subtitle = "bundle exec rubocop on git modified .rb files", icon = "code", detail = "lint" },
  }
  if project.file_exists(root .. "/bin/dev") then
    items[#items + 1] = { id = "bin_dev", title = "Start Dev Server (bin/dev)", subtitle = "bin/dev", icon = "server", detail = "dev" }
  end

  local picked = rex.ui.pick({
    title = "Rails: Run Anything (" .. (root:match("([^/]+)$") or root) .. ")",
    placeholder = "Pick a Rails task...",
    items = items,
  })
  if not picked then
    return
  end

  local cmd, label, keep_open = nil, picked, true
  if picked == "console" then
    cmd, label, keep_open = rails_bin .. " console", "rails c", false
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
  elseif picked == "rspec_failed" then
    cmd, label = (opts.rspec_cmd or "bundle exec rspec") .. " --only-failures", "rspec --only-failures"
  elseif picked == "rubocop_changed" then
    cmd = "{ git diff --name-only --diff-filter=ACMR HEAD -- '*.rb'; git ls-files --others --exclude-standard -- '*.rb'; } | sort -u | xargs -r bundle exec rubocop"
    label = "rubocop (diff)"
  elseif picked == "bin_dev" then
    cmd, label, keep_open = "bin/dev", "bin/dev", false
  end

  if cmd then
    runner.open_split(ctx, {
      cwd = root,
      cmd = cmd,
      label = label,
      direction = opts.split_direction or "horizontal",
      side = "after",
      focus = true,
      keep_open = keep_open,
      shell = opts.shell,
    })
  end
end

---Register rex-rails Command Palette actions (and optional keybindings) in Rex's `init.lua`.
---@param opts? { editor?: string, shell?: string, rspec_cmd?: string, split_direction?: string, keybindings?: table<string, string> }
function M.setup(opts, _ctx)
  opts = opts or {}

  rex.action({
    name = "rails_schema",
    title = "Rails: Schema Inspector…",
    category = "Rails",
    description = "Search tables, columns, indexes, and foreign keys in db/schema.rb or db/structure.sql",
    keywords = "schema schemainspector db table column structure.sql schema.rb rails",
    run = function(ctx) action_schema(ctx, opts) end,
  })

  rex.action({
    name = "rails_rspec_related",
    title = "Rails: Run Related RSpec…",
    category = "Rails",
    description = "Map changed git files to matching RSpec files and run them in a split pane",
    keywords = "rspec test spec rails",
    run = function(ctx) action_rspec_related(ctx, opts) end,
  })

  rex.action({
    name = "rails_rspec_failed",
    title = "Rails: Rerun Failed RSpec (--only-failures)",
    category = "Rails",
    description = "Rerun failed RSpec examples with --only-failures in a split pane",
    keywords = "rspec failed rerun test rails",
    run = function(ctx) action_rspec_failed(ctx, opts) end,
  })

  rex.action({
    name = "rails_gem_source",
    title = "Rails: Open Gem Source…",
    category = "Rails",
    description = "Search Gemfile.lock and open a gem's source directory in editor, shell, or leaf",
    keywords = "gem bundle gemfile source rails",
    run = function(ctx) action_gem_source(ctx, opts) end,
  })

  rex.action({
    name = "rails_run",
    title = "Rails: Run Anything…",
    category = "Rails",
    description = "Quick launcher for rails console, routes, migrations, rubocop, and bin/dev",
    keywords = "rails console routes migrate rubocop run",
    run = function(ctx) action_run_anything(ctx, opts) end,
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

local project = require("rex-rails.project")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")

local M = {}

M.MAX_PICK_ITEMS = 2000

local function match_query(item, q_lower)
  if type(item.title) == "string" and item.title:lower():find(q_lower, 1, true) then
    return true
  end
  if type(item.subtitle) == "string" and item.subtitle:lower():find(q_lower, 1, true) then
    return true
  end
  if type(item.detail) == "string" and item.detail:lower():find(q_lower, 1, true) then
    return true
  end
  return false
end

---Cap picker items to `limit`, returning `(capped_items, was_truncated)`.
---@param items table[]
---@param limit? integer
---@return table[]
---@return boolean
function M.cap_items(items, limit)
  local max_items = limit or M.MAX_PICK_ITEMS
  if #items <= max_items then
    return items, false
  end
  local out = {}
  for i = 1, max_items do
    out[i] = items[i]
  end
  return out, true
end

---Present `rex.ui.pick` with automatic truncation notice and substring pre-filter when items exceed the display cap.
---@param spec { title: string, placeholder?: string, items: table[], max_items?: integer }
---@return any picked
---@return string? why
function M.pick(spec)
  local max_items = spec.max_items or M.MAX_PICK_ITEMS
  local all_items = spec.items or {}
  local filter_query = nil

  while true do
    local working = all_items
    if filter_query and filter_query ~= "" then
      local q_lower = filter_query:lower()
      working = {}
      for i = 1, #all_items do
        if match_query(all_items[i], q_lower) then
          working[#working + 1] = all_items[i]
        end
      end
    end

    local capped, truncated = M.cap_items(working, max_items)
    local display_items = capped
    local title = spec.title

    if truncated or filter_query then
      display_items = {}
      if filter_query then
        display_items[#display_items + 1] = {
          id = "__clear_filter__",
          title = string.format("Clear filter (%q — %d matches)", filter_query, #working),
          subtitle = string.format("Return to all %d items", #all_items),
          icon = "gear",
          detail = "reset",
        }
      end
      if truncated then
        display_items[#display_items + 1] = {
          id = "__filter_all__",
          title = string.format("Filter all %d items…", #working),
          subtitle = string.format("Showing first %d of %d — enter text to search all items", max_items, #working),
          icon = "gear",
          detail = "filter",
        }
        title = string.format("%s [showing %d/%d]", title, max_items, #working)
      elseif filter_query then
        title = string.format("%s [filter: %s (%d)]", title, filter_query, #working)
      end
      for i = 1, #capped do
        display_items[#display_items + 1] = capped[i]
      end
    end

    local picked, why = rex.ui.pick({
      title = title,
      placeholder = spec.placeholder,
      items = display_items,
    })

    if picked == "__filter_all__" then
      if rex.ui and rex.ui.input then
        local q = rex.ui.input({
          title = "Filter " .. spec.title,
          placeholder = "Enter substring to search across all " .. tostring(#all_items) .. " items...",
          confirm = "Filter",
        })
        if q ~= nil and q ~= "" then
          filter_query = q
        end
      end
    elseif picked == "__clear_filter__" then
      filter_query = nil
    else
      return picked, why
    end
  end
end

function M.root_suffix(root, from_sibling)
  local base = root:match("([^/]+)$") or root
  if from_sibling then
    return " [" .. base .. " · sibling]"
  end
  return " [" .. base .. "]"
end

function M.notify_error(title, msg)
  rex.ui.pick({
    title = title,
    placeholder = "Press Escape to close",
    items = {
      { id = "err", title = msg, icon = "gear" },
    },
  })
end

local function expand_home(path)
  if type(path) == "string" and path:sub(1, 2) == "~/" then
    local home = os.getenv("HOME")
    if home and home ~= "" then
      return home .. path:sub(2)
    end
  end
  return path
end

---Merge matching per-project overrides from `opts.projects` into a shallow copy of `opts`.
---@param opts? table
---@param rails_root? string
---@return table
function M.resolve_opts(opts, rails_root)
  local base = type(opts) == "table" and opts or {}
  if type(base.projects) ~= "table" or type(rails_root) ~= "string" or rails_root == "" then
    return base
  end
  local best_len = -1
  local best_override = nil
  for pattern, override in pairs(base.projects) do
    if type(pattern) == "string" and pattern ~= "" and type(override) == "table" then
      local expanded = expand_home(pattern):gsub("/+$", "")
      local matched = rails_root == expanded
        or rails_root:sub(1, #expanded + 1) == (expanded .. "/")
        or (expanded:sub(1, 1) ~= "/" and rails_root:find(expanded, 1, true) ~= nil)
      if matched and #expanded > best_len then
        best_len = #expanded
        best_override = override
      end
    end
  end
  if not best_override then
    return base
  end
  local merged = {}
  for k, v in pairs(base) do
    merged[k] = v
  end
  for k, v in pairs(best_override) do
    merged[k] = v
  end
  return merged
end

function M.get_editor_label(opts)
  return runner.resolve_editor(opts.editor, opts.shell, opts)
end

function M.get_rspec_cmd(opts, root)
  local eff = root and M.resolve_opts(opts, root) or opts
  return (eff and eff.rspec_cmd) or "bundle exec rspec"
end

function M.get_rubocop_cmd(opts, root)
  local eff = root and M.resolve_opts(opts, root) or opts
  return (eff and eff.rubocop_cmd) or "bundle exec rubocop"
end

function M.rails_bin_for(root, opts)
  local eff = root and M.resolve_opts(opts, root) or opts
  if eff and type(eff.rails_cmd) == "string" and eff.rails_cmd ~= "" then
    return eff.rails_cmd
  end
  return project.file_exists(root .. "/bin/rails") and "bin/rails" or "bundle exec rails"
end

function M.open_file(ctx, root, file, opts, extra)
  return runner.open_file(ctx, {
    cwd = (extra and extra.cwd) or root,
    file = file,
    line = extra and extra.line or nil,
    mode = extra and extra.mode or nil,
    editor = opts.editor,
    frex_viewer = opts.frex_viewer,
    shell = opts.shell,
    shell_args = opts.shell_args,
    split_direction = opts.split_direction,
  })
end

function M.open_split(ctx, root, opts, extra)
  return runner.open_split(ctx, {
    cwd = (extra and extra.cwd) or root,
    cmd = extra and extra.cmd or nil,
    label = extra and extra.label or nil,
    direction = (extra and extra.direction) or opts.split_direction or "horizontal",
    side = (extra and extra.side) or "after",
    focus = extra == nil or extra.focus ~= false,
    keep_open = extra and extra.keep_open or false,
    reuse_label = extra and extra.reuse_label or false,
    replace_label_prefix = extra and extra.replace_label_prefix or nil,
    shell = opts.shell,
    shell_args = opts.shell_args,
  })
end

function M.run_rspec_command(ctx, root, cmd, label, opts)
  local pane_label = label or "rspec"
  if pane_label:sub(1, 5) ~= "rspec" then
    pane_label = "rspec: " .. pane_label
  end
  rspec.set_last_command(root, cmd, label)
  M.open_split(ctx, root, opts, {
    cmd = cmd,
    label = pane_label,
    keep_open = true,
    replace_label_prefix = "rspec",
  })
end

function M.index_tables(tables)
  local by_name = {}
  for i = 1, #tables do
    by_name[tables[i].name] = tables[i]
  end
  return by_name
end

return M

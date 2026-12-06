local project = require("rex-rails.project")
local related = require("rex-rails.related")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")
local schema = require("rex-rails.schema")
local common = require("rex-rails.ui.common")
local ui_schema = require("rex-rails.ui.schema")

local M = {}

function M.action_related(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Jump to Related", err)
    return
  end
  opts = common.resolve_opts(opts, root)

  local sources = related.list_sources(root)
  if #sources == 0 then
    common.notify_error("Rails: Jump to Related", "No Ruby files found under app/ or lib/ in " .. root)
    return
  end

  local _, changed = rspec.find_related_specs(root)
  local changed_set = {}
  for i = 1, #changed do
    changed_set[changed[i]] = true
  end

  local items = {}
  local added = {}
  for i = 1, #changed do
    local rel = changed[i]
    if project.file_exists(root .. "/" .. rel) then
      added[rel] = true
      items[#items + 1] = {
        id = rel,
        title = rel,
        subtitle = "Modified in working tree",
        icon = "code",
        detail = "modified",
      }
    end
  end
  for i = 1, #sources do
    local rel = sources[i]
    if not added[rel] then
      items[#items + 1] = {
        id = rel,
        title = rel,
        subtitle = rel:match("^([^/]+/[^/]+)") or "app",
        icon = "code",
        detail = changed_set[rel] and "modified" or "",
      }
    end
  end

  local editor_label = common.get_editor_label(opts)
  local rspec_cmd = common.get_rspec_cmd(opts)
  local tables = nil
  local by_name = nil

  while true do
    local picked_src = common.pick({
      title = string.format("Rails: Jump to Related (%d files)%s", #sources, common.root_suffix(root, from_sibling)),
      placeholder = "Pick a model, controller, spec, or factory...",
      items = items,
    })
    if not picked_src then
      return
    end

    if by_name == nil then
      tables = schema.load(root)
      by_name = tables and common.index_tables(tables) or {}
    end

    local rel_items, table_name = related.find_related(root, picked_src)
    local matched_tbl = table_name and by_name[table_name] or nil

    local pick_items = {
      {
        id = "open:" .. picked_src,
        title = "Open " .. picked_src,
        subtitle = "Selected file (" .. editor_label .. ")",
        icon = "code",
        detail = "source",
      },
    }
    if matched_tbl then
      pick_items[#pick_items + 1] = {
        id = "schema:" .. matched_tbl.name,
        title = "Schema: " .. matched_tbl.name,
        subtitle = string.format("%d cols · %d idx · %d FKs",
          #matched_tbl.columns, #matched_tbl.indexes, #matched_tbl.foreign_keys),
        icon = "database",
        detail = "schema",
      }
    end
    for i = 1, #rel_items do
      local it = rel_items[i]
      pick_items[#pick_items + 1] = {
        id = "open:" .. it.rel_path,
        title = it.kind .. ": " .. it.rel_path,
        subtitle = "Open with " .. editor_label,
        icon = it.icon,
        detail = it.kind,
      }
      if it.rel_path:match("_spec%.rb$") then
        pick_items[#pick_items + 1] = {
          id = "run:" .. it.rel_path,
          title = "Run " .. it.rel_path,
          subtitle = rspec_cmd .. " " .. it.rel_path,
          icon = "terminal",
          detail = "rspec",
        }
      end
    end
    pick_items[#pick_items + 1] = {
      id = "__back__",
      title = "← Back to Files",
      subtitle = "Or press Escape to go back",
      icon = "folder",
      detail = "Esc",
    }

    while true do
      local choice, why = common.pick({
        title = "Related to " .. picked_src,
        placeholder = "Jump to related file, schema, or run spec... (Esc to go back)",
        items = pick_items,
      })
      if not choice then
        if why == nil or why == "cancelled" then
          break
        end
        return
      elseif choice == "__back__" then
        break
      elseif choice:sub(1, 5) == "open:" then
        common.open_file(ctx, root, root .. "/" .. choice:sub(6), opts)
        return
      elseif choice:sub(1, 4) == "run:" then
        local sp = choice:sub(5)
        common.run_rspec_command(ctx, root, rspec_cmd .. " " .. runner.shell_quote(sp), sp:match("([^/]+)$") or "rspec", opts)
        return
      elseif choice:sub(1, 7) == "schema:" then
        local tname = choice:sub(8)
        if by_name[tname] then
          local back = ui_schema.inspect_table(ctx, root, by_name[tname], tables, by_name, opts, true)
          if not back then
            return
          end
        end
      end
    end
  end
end

return M

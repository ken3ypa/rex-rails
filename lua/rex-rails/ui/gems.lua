local gems = require("rex-rails.gems")
local project = require("rex-rails.project")
local runner = require("rex-rails.runner")
local common = require("rex-rails.ui.common")

local M = {}

function M.action_gem_source(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Open Gem Source", err)
    return
  end
  opts = common.resolve_opts(opts, root)

  local list, lock_err = gems.parse_gemfile_lock(root)
  if not list then
    common.notify_error("Rails: Open Gem Source", lock_err)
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

  local editor_label = common.get_editor_label(opts)
  while true do
    local gem_name = common.pick({
      title = string.format("Rails Gems: %d locked in Gemfile.lock%s", #list, common.root_suffix(root, from_sibling)),
      placeholder = "Filter gems...",
      items = items,
    })
    if not gem_name then
      return
    end

    local gem_path, path_err = gems.resolve_gem_path(root, gem_name, opts)
    if not gem_path then
      common.notify_error("Rails: Open Gem Source (" .. gem_name .. ")", path_err)
    else
      local open_items = {
        { id = "editor", title = "Open in editor (" .. editor_label .. ")", subtitle = gem_path, icon = "code" },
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
      open_items[#open_items + 1] = {
        id = "__back__",
        title = "← Back to Gems",
        subtitle = "Or press Escape to go back",
        icon = "package",
        detail = "Esc",
      }

      local action, why = rex.ui.pick({
        title = "Gem: " .. gem_name,
        placeholder = "Choose how to open... (Esc to go back)",
        items = open_items,
      })
      if not action then
        if why ~= nil and why ~= "cancelled" then
          return
        end
      elseif action == "editor" then
        common.open_file(ctx, root, gem_path, opts, { cwd = gem_path })
        return
      elseif action == "shell" then
        common.open_split(ctx, root, opts, { cwd = gem_path, label = gem_name })
        return
      elseif action == "copy" then
        runner.copy_to_clipboard(gem_path)
        return
      elseif action:sub(1, 5) == "leaf:" then
        common.open_file(ctx, root, action:sub(6), opts, { cwd = gem_path, mode = "leaf" })
        return
      end
    end
  end
end

return M

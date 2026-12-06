local project = require("rex-rails.project")
local routes = require("rex-rails.routes")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")
local common = require("rex-rails.ui.common")

local M = {}

function M.action_routes(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Search Routes", err)
    return
  end
  opts = common.resolve_opts(opts, root)

  local force_refresh = false
  while true do
    local list, was_cached, load_err = routes.load(root, {
      rails_cmd = opts.rails_cmd,
      shell = opts.shell,
      shell_args = opts.shell_args,
      no_cache = force_refresh,
    })
    force_refresh = false
    if not list then
      common.notify_error("Rails: Search Routes", load_err)
      return
    end
    if #list == 0 then
      common.notify_error("Rails: Search Routes", "No routes parsed from rails routes output in " .. root)
      return
    end

    local items = {}
    local by_id = {}
    for i = 1, #list do
      local r = list[i]
      local id = "route:" .. tostring(i)
      by_id[id] = r
      local title = (r.verb ~= "" and (r.verb .. " ") or "") .. r.uri
      local sub_parts = { r.target }
      if r.prefix ~= "" then
        sub_parts[#sub_parts + 1] = r.prefix .. "_path"
      end
      if r.constraints and r.constraints ~= "" then
        sub_parts[#sub_parts + 1] = r.constraints
      end
      items[#items + 1] = {
        id = id,
        title = title,
        subtitle = table.concat(sub_parts, " · "),
        icon = "globe",
        detail = r.prefix ~= "" and r.prefix or r.verb,
      }
    end
    items[#items + 1] = {
      id = "__refresh__",
      title = "Refresh routes (re-run rails routes)",
      subtitle = was_cached and "Loaded from config/routes* fingerprint cache" or "Freshly loaded",
      icon = "gear",
      detail = "refresh",
    }

    local picked = common.pick({
      title = string.format("Rails Routes: %d%s%s", #list, was_cached and " (cached)" or "", common.root_suffix(root, from_sibling)),
      placeholder = "Filter by URI, verb, prefix, or controller#action...",
      items = items,
    })
    if not picked then
      return
    end

    if picked == "__refresh__" then
      routes.clear_cache(root)
      force_refresh = true
    else
      local r = by_id[picked]
      if not r then
        return
      end
      local editor_label = common.get_editor_label(opts)
      local rspec_cmd = common.get_rspec_cmd(opts, root)
      local sub_items = {}
      local ctrl_hit = r.controller and routes.find_controller_action(root, r.controller, r.action) or nil
      if ctrl_hit then
        sub_items[#sub_items + 1] = {
          id = "open_ctrl",
          title = string.format("Open %s:%d (%s)", ctrl_hit.rel_path, ctrl_hit.line, editor_label),
          subtitle = r.action and ("Jump directly to `def " .. r.action .. "`") or "Open controller",
          icon = "code",
          detail = "controller",
        }
        local spec_cands = rspec.spec_candidates_for_file(ctrl_hit.rel_path)
        for i = 1, #spec_cands do
          local sp = spec_cands[i]
          if project.file_exists(root .. "/" .. sp) then
            sub_items[#sub_items + 1] = {
              id = "run:" .. sp,
              title = "Run " .. sp,
              subtitle = rspec_cmd .. " " .. sp,
              icon = "terminal",
              detail = "rspec",
            }
            sub_items[#sub_items + 1] = {
              id = "open_spec:" .. sp,
              title = "Open " .. sp,
              subtitle = "Opens with " .. editor_label,
              icon = "code",
              detail = "spec",
            }
          end
        end
      end
      sub_items[#sub_items + 1] = {
        id = "copy_uri",
        title = "Copy URI (" .. r.uri .. ")",
        subtitle = (r.verb ~= "" and (r.verb .. " ") or "") .. r.uri,
        icon = "globe",
        detail = "copy",
      }
      if r.prefix ~= "" then
        sub_items[#sub_items + 1] = {
          id = "copy_helper",
          title = "Copy path helper (" .. r.prefix .. "_path)",
          subtitle = r.prefix .. "_path",
          icon = "tag",
          detail = "copy",
        }
      end
      sub_items[#sub_items + 1] = {
        id = "__back__",
        title = "← Back to Routes",
        subtitle = "Or press Escape to go back",
        icon = "globe",
        detail = "Esc",
      }

      local action, why = rex.ui.pick({
        title = ((r.verb ~= "" and (r.verb .. " ") or "") .. r.uri .. " -> " .. r.target),
        placeholder = "Jump to controller action, run spec, or copy... (Esc to go back)",
        items = sub_items,
      })
      if not action then
        if why ~= nil and why ~= "cancelled" then
          return
        end
      elseif action == "open_ctrl" and ctrl_hit then
        common.open_file(ctx, root, ctrl_hit.abs_path, opts, { line = ctrl_hit.line })
        return
      elseif action:sub(1, 4) == "run:" then
        local sp = action:sub(5)
        common.run_rspec_command(ctx, root, rspec_cmd .. " " .. runner.shell_quote(sp), sp:match("([^/]+)$") or "rspec", opts)
        return
      elseif action:sub(1, 10) == "open_spec:" then
        common.open_file(ctx, root, root .. "/" .. action:sub(11), opts)
        return
      elseif action == "copy_uri" then
        runner.copy_to_clipboard(r.uri)
        return
      elseif action == "copy_helper" then
        runner.copy_to_clipboard(r.prefix .. "_path")
        return
      end
    end
  end
end

return M

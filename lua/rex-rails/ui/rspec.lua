local project = require("rex-rails.project")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")
local common = require("rex-rails.ui.common")

local M = {}

local function quote_list(list)
  local q = {}
  for i = 1, #list do
    q[i] = runner.shell_quote(list[i])
  end
  return table.concat(q, " ")
end

function M.action_rspec_related(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Run Related RSpec", err)
    return
  end
  opts = common.resolve_opts(opts, root)

  local wt_specs, wt_changed, git_err = rspec.find_related_specs(root)
  if git_err then
    common.notify_error("Rails: Run Related RSpec", git_err)
    return
  end

  local branch_specs, branch_changed, base_ref = rspec.find_branch_diff_specs(root)

  local rspec_cmd = common.get_rspec_cmd(opts)
  local items = {}

  if #wt_specs > 0 then
    items[#items + 1] = {
      id = "__all_wt__",
      title = string.format("Run all %d working-tree related spec(s)", #wt_specs),
      subtitle = table.concat(wt_specs, ", "),
      icon = "terminal",
      detail = "working",
    }
  end

  if #branch_specs > 0 then
    items[#items + 1] = {
      id = "__all_branch__",
      title = string.format("Run all %d branch-diff spec(s) (%s...HEAD)", #branch_specs, base_ref or "base"),
      subtitle = table.concat(branch_specs, ", "),
      icon = "terminal",
      detail = "branch",
    }
  end

  local last = rspec.get_last_command(root)
  if last then
    items[#items + 1] = {
      id = "__last__",
      title = "Rerun last RSpec (" .. last.label .. ")",
      subtitle = last.cmd,
      icon = "clock",
      detail = "last",
    }
  end

  items[#items + 1] = {
    id = "__failed__",
    title = "Rerun failed specs (--only-failures)",
    subtitle = rspec_cmd .. " --only-failures",
    icon = "clock",
    detail = "failed",
  }

  local seen = {}
  for i = 1, #wt_specs do
    local sp = wt_specs[i]
    seen[sp] = true
    items[#items + 1] = {
      id = sp,
      title = sp,
      subtitle = rspec_cmd .. " " .. sp,
      icon = "code",
      detail = "working",
    }
  end
  for i = 1, #branch_specs do
    local sp = branch_specs[i]
    if not seen[sp] then
      seen[sp] = true
      items[#items + 1] = {
        id = sp,
        title = sp,
        subtitle = rspec_cmd .. " " .. sp,
        icon = "code",
        detail = "branch",
      }
    end
  end

  local title
  if #wt_specs > 0 then
    title = string.format("Rails RSpec (%d working · %d branch specs)", #wt_specs, #branch_specs)
  elseif #branch_specs > 0 then
    title = string.format("Rails RSpec (%d branch specs from %d files vs %s)", #branch_specs, #branch_changed, base_ref or "base")
  else
    title = string.format("Rails RSpec (no related specs for %d changed files)", #wt_changed)
  end

  local picked = common.pick({
    title = title .. common.root_suffix(root, from_sibling),
    placeholder = "Pick spec(s) to run in a split pane...",
    items = items,
  })
  if not picked then
    return
  end

  local cmd, label
  if picked == "__all_wt__" then
    cmd = rspec_cmd .. " " .. quote_list(wt_specs)
    label = "rspec (" .. tostring(#wt_specs) .. ")"
  elseif picked == "__all_branch__" then
    cmd = rspec_cmd .. " " .. quote_list(branch_specs)
    label = "rspec branch (" .. tostring(#branch_specs) .. ")"
  elseif picked == "__last__" and last then
    cmd, label = last.cmd, last.label
  elseif picked == "__failed__" then
    cmd = rspec_cmd .. " --only-failures"
    label = "rspec --only-failures"
  else
    cmd = rspec_cmd .. " " .. runner.shell_quote(picked)
    label = picked:match("([^/]+)$") or "rspec"
  end

  common.run_rspec_command(ctx, root, cmd, label, opts)
end

function M.action_rspec_file(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Run RSpec File", err)
    return
  end
  opts = common.resolve_opts(opts, root)

  local all_specs = rspec.list_all_specs(root)
  if #all_specs == 0 then
    common.notify_error("Rails: Run RSpec File", "No *_spec.rb files found under spec/ in " .. root)
    return
  end

  local rspec_cmd = common.get_rspec_cmd(opts)
  local items = {}
  local last = rspec.get_last_command(root)
  if last then
    items[#items + 1] = {
      id = "__last__",
      title = "Rerun last RSpec (" .. last.label .. ")",
      subtitle = last.cmd,
      icon = "clock",
      detail = "last",
    }
  end
  for i = 1, #all_specs do
    local sp = all_specs[i]
    items[#items + 1] = {
      id = sp,
      title = sp,
      subtitle = rspec_cmd .. " " .. sp,
      icon = "code",
      detail = "spec",
    }
  end

  local picked = common.pick({
    title = string.format("Rails RSpec Files (%d)%s", #all_specs, common.root_suffix(root, from_sibling)),
    placeholder = "Fuzzy-search spec file to run...",
    items = items,
  })
  if not picked then
    return
  end

  if picked == "__last__" and last then
    common.run_rspec_command(ctx, root, last.cmd, last.label, opts)
  else
    local cmd = rspec_cmd .. " " .. runner.shell_quote(picked)
    local label = picked:match("([^/]+)$") or "rspec"
    common.run_rspec_command(ctx, root, cmd, label, opts)
  end
end

function M.action_rspec_failed(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Rerun Failed RSpec", err)
    return
  end
  opts = common.resolve_opts(opts, root)
  local rspec_cmd = common.get_rspec_cmd(opts, root)
  local failed = rspec.find_failed_examples(ctx, root)
  if #failed == 0 then
    common.run_rspec_command(ctx, root, rspec_cmd .. " --only-failures", "rspec --only-failures", opts)
    return
  end

  local editor_label = common.get_editor_label(opts)
  local items = {
    {
      id = "__all_failed__",
      title = string.format("Rerun all failed specs (--only-failures · %d detected)", #failed),
      subtitle = rspec_cmd .. " --only-failures",
      icon = "terminal",
      detail = "all",
    },
  }
  local by_id = {}
  for i = 1, #failed do
    local ex = failed[i]
    local id = "ex:" .. tostring(i)
    by_id[id] = ex
    local sub = ex.description or (ex.duration and ("failed in " .. ex.duration)) or (rspec_cmd .. " " .. ex.target)
    items[#items + 1] = {
      id = id,
      title = ex.target,
      subtitle = sub,
      icon = "code",
      detail = ex.source or "failed",
    }
  end

  while true do
    local picked = common.pick({
      title = string.format("Failed RSpec Examples (%d)%s", #failed, common.root_suffix(root, from_sibling)),
      placeholder = "Pick a failed example to rerun or jump to its line...",
      items = items,
    })
    if not picked then
      return
    end
    if picked == "__all_failed__" then
      common.run_rspec_command(ctx, root, rspec_cmd .. " --only-failures", "rspec --only-failures", opts)
      return
    end
    local chosen = by_id[picked]
    if not chosen then
      return
    end
    local action, why = rex.ui.pick({
      title = chosen.target,
      placeholder = "Run this example or open in editor... (Esc to go back)",
      items = {
        {
          id = "run",
          title = "Run this example",
          subtitle = rspec_cmd .. " " .. chosen.target,
          icon = "terminal",
          detail = "rspec",
        },
        {
          id = "open",
          title = string.format("Open %s%s (%s)", chosen.file, chosen.line and (":" .. tostring(chosen.line)) or "", editor_label),
          subtitle = chosen.description or chosen.file,
          icon = "code",
          detail = "editor",
        },
        {
          id = "__back__",
          title = "← Back to Failed Examples",
          subtitle = "Or press Escape to go back",
          icon = "clock",
          detail = "Esc",
        },
      },
    })
    if not action then
      if why ~= nil and why ~= "cancelled" then
        return
      end
    elseif action == "run" then
      local label = chosen.target:match("([^/]+)$") or "rspec"
      common.run_rspec_command(ctx, root, rspec_cmd .. " " .. runner.shell_quote(chosen.target), label, opts)
      return
    elseif action == "open" then
      common.open_file(ctx, root, root .. "/" .. chosen.file, opts, { line = chosen.line })
      return
    end
  end
end

return M

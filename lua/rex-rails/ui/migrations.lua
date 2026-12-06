local migrations = require("rex-rails.migrations")
local project = require("rex-rails.project")
local runner = require("rex-rails.runner")
local common = require("rex-rails.ui.common")

local M = {}

function M.action_migrations(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Migrations", err)
    return
  end
  opts = common.resolve_opts(opts, root)

  local list, applied = migrations.list(root)
  if #list == 0 then
    common.notify_error("Rails: Migrations", "No migration files found in db/migrate/ under " .. root)
    return
  end

  local branch_migs, base_ref = migrations.find_branch_migrations(root)
  local branch_set = {}
  for i = 1, #branch_migs do
    branch_set[branch_migs[i].version] = true
  end

  local pending_count = 0
  for i = 1, #list do
    if list[i].pending then
      pending_count = pending_count + 1
    end
  end

  local rails_bin = common.rails_bin_for(root, opts)
  local items = {}
  if pending_count > 0 then
    items[#items + 1] = {
      id = "__migrate__",
      title = string.format("Run db:migrate (%d pending)", pending_count),
      subtitle = rails_bin .. " db:migrate",
      icon = "database",
      detail = "PENDING",
    }
  end
  if #branch_migs > 0 then
    local vers = {}
    for i = 1, math.min(#branch_migs, 3) do
      vers[#vers + 1] = branch_migs[i].version
    end
    local summary = table.concat(vers, ", ") .. (#branch_migs > 3 and ", …" or "")
    items[#items + 1] = {
      id = "__rollback_branch__",
      title = string.format("Rollback %d branch migration(s) (%s...HEAD)", #branch_migs, base_ref or "base"),
      subtitle = "db:migrate:down newest-first: " .. summary,
      icon = "database",
      detail = "branch",
    }
  end

  local by_ver = {}
  for i = 1, #list do
    local m = list[i]
    by_ver[m.version] = m
    local tags = {}
    if m.pending then
      tags[#tags + 1] = "[PENDING]"
    end
    if branch_set[m.version] then
      tags[#tags + 1] = "[BRANCH]"
    end
    local prefix = #tags > 0 and (table.concat(tags, " ") .. " ") or ""
    local detail = m.pending and "PENDING" or (branch_set[m.version] and "BRANCH" or m.version)
    items[#items + 1] = {
      id = "mig:" .. m.version,
      title = prefix .. m.name,
      subtitle = m.rel_path,
      icon = "document",
      detail = detail,
    }
  end

  items[#items + 1] = {
    id = "__migrate_status__",
    title = "Run db:migrate:status (exact DB check)",
    subtitle = rails_bin .. " db:migrate:status",
    icon = "database",
    detail = "status",
  }
  items[#items + 1] = {
    id = "__test_prepare__",
    title = "Run db:test:prepare",
    subtitle = rails_bin .. " db:test:prepare",
    icon = "database",
    detail = "test db",
  }

  local status_label
  if pending_count > 0 then
    status_label = string.format("%d pending", pending_count)
  elseif applied and applied.approximate then
    status_label = "none above schema.rb version"
  elseif applied and applied.mode == "set" then
    status_label = "all applied"
  else
    status_label = "status unknown"
  end

  local title = string.format("Rails Migrations: %d total (%s)%s", #list, status_label, common.root_suffix(root, from_sibling))
  local editor_label = common.get_editor_label(opts)

  while true do
    local picked = common.pick({
      title = title,
      placeholder = "Filter migrations by name or version...",
      items = items,
    })
    if not picked then
      return
    end

    if picked == "__migrate__" then
      common.open_split(ctx, root, opts, { cmd = rails_bin .. " db:migrate", label = "db:migrate", keep_open = true })
      return
    elseif picked == "__rollback_branch__" then
      local rollback_cmd = migrations.build_rollback_command(rails_bin, branch_migs)
      if rollback_cmd then
        local confirm_items = {
          {
            id = "__confirm__",
            title = string.format("Confirm rollback (%d migration(s) newest-first)", #branch_migs),
            subtitle = rollback_cmd,
            icon = "database",
            detail = "run",
          },
          {
            id = "__back__",
            title = "← Back to Migrations",
            subtitle = "Cancel rollback",
            icon = "document",
            detail = "Esc",
          },
        }
        for i = 1, #branch_migs do
          local bm = branch_migs[i]
          confirm_items[#confirm_items + 1] = {
            id = "open:" .. bm.abs_path,
            title = bm.version .. "_" .. bm.name .. ".rb",
            subtitle = "Inspect migration before rolling back",
            icon = "document",
            detail = "#" .. tostring(i),
          }
        end
        local conf = rex.ui.pick({
          title = string.format("Rollback %d branch migration(s)?", #branch_migs),
          placeholder = "Confirm rollback or open a migration to inspect... (Esc to go back)",
          items = confirm_items,
        })
        if conf == "__confirm__" then
          common.open_split(ctx, root, opts, { cmd = rollback_cmd, label = "migrate:down (branch)", keep_open = true })
          return
        elseif conf and conf:sub(1, 5) == "open:" then
          common.open_file(ctx, root, conf:sub(6), opts)
          return
        end
      end
    elseif picked == "__migrate_status__" then
      common.open_split(ctx, root, opts, { cmd = rails_bin .. " db:migrate:status", label = "db:migrate:status", keep_open = true })
      return
    elseif picked == "__test_prepare__" then
      common.open_split(ctx, root, opts, { cmd = rails_bin .. " db:test:prepare", label = "db:test:prepare", keep_open = true })
      return
    end

    local ver = picked:match("^mig:(.+)$")
    local mig = ver and by_ver[ver] or nil
    if not mig then
      return
    end

    local action, why = rex.ui.pick({
      title = mig.version .. "_" .. mig.name .. ".rb",
      placeholder = "Choose action for this migration... (Esc to go back)",
      items = {
        { id = "open", title = "Open in editor (" .. editor_label .. ")", subtitle = mig.rel_path, icon = "code" },
        { id = "leaf", title = "Preview in leaf", subtitle = mig.rel_path, icon = "document" },
        { id = "up", title = "Run db:migrate:up", subtitle = rails_bin .. " db:migrate:up VERSION=" .. mig.version, icon = "database" },
        { id = "down", title = "Run db:migrate:down", subtitle = rails_bin .. " db:migrate:down VERSION=" .. mig.version, icon = "database" },
        { id = "redo", title = "Run db:migrate:redo", subtitle = rails_bin .. " db:migrate:redo VERSION=" .. mig.version, icon = "database" },
        { id = "copy", title = "Copy version (" .. mig.version .. ")", subtitle = mig.version, icon = "tag" },
        { id = "__back__", title = "← Back to Migrations", subtitle = "Or press Escape to go back", icon = "document", detail = "Esc" },
      },
    })
    if not action then
      if why ~= nil and why ~= "cancelled" then
        return
      end
    elseif action == "open" then
      common.open_file(ctx, root, mig.abs_path, opts)
      return
    elseif action == "leaf" then
      common.open_file(ctx, root, mig.abs_path, opts, { mode = "leaf" })
      return
    elseif action == "up" then
      common.open_split(ctx, root, opts, { cmd = rails_bin .. " db:migrate:up VERSION=" .. mig.version, label = "migrate:up", keep_open = true })
      return
    elseif action == "down" then
      common.open_split(ctx, root, opts, { cmd = rails_bin .. " db:migrate:down VERSION=" .. mig.version, label = "migrate:down", keep_open = true })
      return
    elseif action == "redo" then
      common.open_split(ctx, root, opts, { cmd = rails_bin .. " db:migrate:redo VERSION=" .. mig.version, label = "migrate:redo", keep_open = true })
      return
    elseif action == "copy" then
      runner.copy_to_clipboard(mig.version)
      return
    end
  end
end

return M

local gems = require("rex-rails.gems")
local migrations = require("rex-rails.migrations")
local project = require("rex-rails.project")
local related = require("rex-rails.related")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")
local schema = require("rex-rails.schema")

local M = {
  project = project,
  schema = schema,
  gems = gems,
  rspec = rspec,
  migrations = migrations,
  related = related,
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

local function get_editor_label(opts)
  return runner.resolve_editor(opts.editor, opts.shell, opts)
end

local function get_rspec_cmd(opts)
  return opts.rspec_cmd or "bundle exec rspec"
end

local function rails_bin_for(root)
  return project.file_exists(root .. "/bin/rails") and "bin/rails" or "bundle exec rails"
end

local function open_file(ctx, root, file, opts, extra)
  local call_opts = {
    cwd = (extra and extra.cwd) or root,
    file = file,
    line = extra and extra.line or nil,
    mode = extra and extra.mode or nil,
    editor = opts.editor,
    frex_viewer = opts.frex_viewer,
    shell = opts.shell,
    shell_args = opts.shell_args,
    split_direction = opts.split_direction,
  }
  return runner.open_file(ctx, call_opts)
end

local function open_split(ctx, root, opts, extra)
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

local function run_rspec_command(ctx, root, cmd, label, opts)
  local pane_label = label or "rspec"
  if pane_label:sub(1, 5) ~= "rspec" then
    pane_label = "rspec: " .. pane_label
  end
  rspec.set_last_command(root, cmd, label)
  open_split(ctx, root, opts, {
    cmd = cmd,
    label = pane_label,
    keep_open = true,
    replace_label_prefix = "rspec",
  })
end

local function index_tables(tables)
  local by_name = {}
  for i = 1, #tables do
    by_name[tables[i].name] = tables[i]
  end
  return by_name
end

local function show_table_migrations(ctx, root, tbl, opts)
  local hits = migrations.find_for_table(root, tbl.name)
  if #hits == 0 then
    notify_error("Migrations for `" .. tbl.name .. "`", "No migration files referencing `" .. tbl.name .. "` found in db/migrate/.")
    return false
  end

  local items = {
    { id = "__back__", title = "← Back to `" .. tbl.name .. "`", icon = "database" },
  }
  local by_id = {}
  for i = 1, #hits do
    local h = hits[i]
    local id = "mig:" .. i
    by_id[id] = h
    local prefix = h.pending and "[PENDING] " or ""
    items[#items + 1] = {
      id = id,
      title = prefix .. h.version .. "_" .. h.name .. ".rb",
      subtitle = string.format("L%d: %s", h.line, h.snippet or ""),
      icon = "document",
      detail = h.pending and "PENDING" or ("L" .. tostring(h.line)),
    }
  end

  local picked, why = rex.ui.pick({
    title = string.format("Migrations for `%s` (%d)", tbl.name, #hits),
    placeholder = "Pick a migration to open at the matching line... (Esc to go back)",
    items = cap_items(items),
  })
  if not picked then
    return why == nil or why == "cancelled"
  end
  if picked == "__back__" then
    return true
  end
  local chosen = by_id[picked]
  if chosen then
    open_file(ctx, root, chosen.abs_path, opts, { line = chosen.line })
  end
  return false
end

local function inspect_table(ctx, root, start_tbl, tables, by_name, opts, allow_back_to_list)
  local current = start_tbl
  local history = {}
  local status_note = nil

  while current do
    local items = {}
    local editor_label = get_editor_label(opts)

    if #history > 0 then
      local prev = history[#history]
      items[#items + 1] = {
        id = "__back_prev__",
        title = "← Back to `" .. prev.name .. "`",
        subtitle = "Return to previous table",
        icon = "database",
        detail = "back",
      }
    end
    if allow_back_to_list then
      items[#items + 1] = {
        id = "__back_list__",
        title = "← Back to all tables",
        subtitle = string.format("Browse all %d tables", #tables),
        icon = "database",
        detail = "list",
      }
    end

    local models = project.model_candidates(root, current.name)
    for i = 1, #models do
      local rel = models[i]:sub(#root + 2)
      items[#items + 1] = {
        id = "model:" .. models[i],
        title = "Open model: " .. rel,
        subtitle = "Opens with " .. editor_label,
        icon = "code",
        detail = "model",
      }
    end

    local rel_source = current.source:sub(#root + 2)
    items[#items + 1] = {
      id = "open_schema",
      title = string.format("Open %s:%d (%s)", rel_source, current.line or 1, editor_label),
      subtitle = "Jump directly to the table definition",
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
      id = "table_migrations",
      title = "Related migrations (db/migrate)",
      subtitle = "Search migrations mentioning `" .. current.name .. "`",
      icon = "clock",
      detail = "migrate",
    }
    items[#items + 1] = {
      id = "copy_md",
      title = "Copy Markdown table summary (for AI agent / notes)",
      subtitle = string.format("%d cols · %d idx · %d FKs · %d refs",
        #current.columns, #current.indexes, #current.foreign_keys, #(current.referenced_by or {})),
      icon = "database",
      detail = "copy",
    }
    if #current.foreign_keys > 0 then
      items[#items + 1] = {
        id = "copy_md_rels",
        title = "Copy Markdown (+ FK target tables)",
        subtitle = "Include directly referenced tables for full AI agent context",
        icon = "database",
        detail = "copy+",
      }
    end

    for i = 1, #current.columns do
      local c = current.columns[i]
      local flags = {}
      if c.primary_key then
        flags[#flags + 1] = "PK"
      end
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

    for i = 1, #current.indexes do
      local idx = current.indexes[i]
      items[#items + 1] = {
        id = "idx:" .. i,
        title = "INDEX " .. idx.name,
        subtitle = "(" .. table.concat(idx.columns, ", ") .. ")",
        icon = "star",
        detail = idx.unique and "UNIQUE" or "index",
      }
    end

    for i = 1, #current.foreign_keys do
      local fk = current.foreign_keys[i]
      local target_exists = by_name[fk.to_table] ~= nil
      items[#items + 1] = {
        id = "fk:" .. fk.to_table,
        title = "FK " .. (fk.column or "?") .. " -> " .. fk.to_table,
        subtitle = target_exists and ("Jump to table `" .. fk.to_table .. "`") or ("References `" .. fk.to_table .. "`"),
        icon = "link",
        detail = target_exists and "jump" or "FK",
      }
    end

    local refs = current.referenced_by or {}
    for i = 1, #refs do
      local ref = refs[i]
      local src_exists = by_name[ref.from_table] ~= nil
      items[#items + 1] = {
        id = "ref:" .. ref.from_table,
        title = "Referenced by " .. ref.from_table .. "." .. (ref.column or "?"),
        subtitle = src_exists and ("Jump to table `" .. ref.from_table .. "`") or ref.from_table,
        icon = "link",
        detail = "ref",
      }
    end

    local title = "Schema: " .. current.name
    if current.comment and current.comment ~= "" then
      title = title .. " (" .. current.comment .. ")"
    end
    if status_note then
      title = title .. "  [" .. status_note .. "]"
    end
    status_note = nil

    local choice, why = rex.ui.pick({
      title = title,
      placeholder = "Filter columns, indexes, FKs, or pick an action... (Esc to go back)",
      items = cap_items(items),
    })
    if not choice then
      if why == nil or why == "cancelled" then
        if #history > 0 then
          current = table.remove(history)
        elseif allow_back_to_list then
          return true
        else
          return false
        end
      else
        return false
      end
    elseif choice == "__back_prev__" then
      current = table.remove(history)
    elseif choice == "__back_list__" then
      return true
    elseif choice == "open_schema" then
      open_file(ctx, root, current.source, opts, { line = current.line })
      return false
    elseif choice == "open_schema_leaf" then
      open_file(ctx, root, current.source, opts, { mode = "leaf" })
      return false
    elseif choice == "table_migrations" then
      local go_back = show_table_migrations(ctx, root, current, opts)
      if not go_back then
        return false
      end
    elseif choice == "copy_md" then
      local md = schema.format_markdown(current)
      local copied, tool = runner.copy_to_clipboard(md)
      status_note = copied and ("copied Markdown via " .. tool) or "clipboard failed"
    elseif choice == "copy_md_rels" then
      local md = schema.format_markdown_with_relations(current, by_name)
      local copied, tool = runner.copy_to_clipboard(md)
      status_note = copied and ("copied Markdown + FKs via " .. tool) or "clipboard failed"
    elseif choice:sub(1, 6) == "model:" then
      open_file(ctx, root, choice:sub(7), opts)
      return false
    elseif choice:sub(1, 4) == "col:" then
      local col_name = choice:sub(5)
      local copied = runner.copy_to_clipboard(col_name)
      status_note = copied and ("copied `" .. col_name .. "`") or "clipboard failed"
    elseif choice:sub(1, 4) == "idx:" then
      local idx_num = tonumber(choice:sub(5))
      local idx = idx_num and current.indexes[idx_num] or nil
      if idx and idx.line then
        open_file(ctx, root, current.source, opts, { line = idx.line })
        return false
      elseif idx then
        local copied = runner.copy_to_clipboard(idx.name)
        status_note = copied and ("copied `" .. idx.name .. "`") or "clipboard failed"
      end
    elseif choice:sub(1, 3) == "fk:" then
      local target_name = choice:sub(4)
      if by_name[target_name] then
        history[#history + 1] = current
        current = by_name[target_name]
      else
        status_note = "table `" .. target_name .. "` not in schema"
      end
    elseif choice:sub(1, 4) == "ref:" then
      local from_name = choice:sub(5)
      if by_name[from_name] then
        history[#history + 1] = current
        current = by_name[from_name]
      end
    end
  end
  return false
end

local function action_schema(ctx, opts)
  local root, _, err = project.current_rails_root(ctx)
  if not root then
    notify_error("Rails: Schema Inspector", err)
    return
  end

  local sources = schema.list_sources(root)
  if #sources == 0 then
    notify_error("Rails: Schema Inspector", "Neither db/schema.rb nor db/structure.sql found in " .. root)
    return
  end

  local active_source = sources[1]

  while true do
    local tables, source_path, load_err = schema.load(root, active_source)
    if not tables then
      notify_error("Rails: Schema Inspector", load_err)
      return
    end

    local by_name = index_tables(tables)
    local items = {}

    if #sources > 1 then
      items[#items + 1] = {
        id = "__switch_source__",
        title = "Switch schema file…",
        subtitle = string.format("%d schema files detected in db/", #sources),
        icon = "folder",
        detail = "multi-db",
      }
    end

    for i = 1, #tables do
      local t = tables[i]
      local subtitle = string.format("%d cols · %d idx", #t.columns, #t.indexes)
      if #t.foreign_keys > 0 then
        subtitle = subtitle .. string.format(" · %d FK", #t.foreign_keys)
      end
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
    if not picked then
      return
    end

    if picked == "__switch_source__" then
      local src_items = {}
      for i = 1, #sources do
        local s = sources[i]
        src_items[#src_items + 1] = {
          id = s,
          title = s:sub(#root + 2),
          subtitle = s == active_source and "currently active" or "switch to this schema",
          icon = "database",
          detail = s == active_source and "active" or "",
        }
      end
      local next_src = rex.ui.pick({
        title = "Select Schema Source",
        placeholder = "Choose a schema file...",
        items = src_items,
      })
      if next_src then
        active_source = next_src
      end
    elseif by_name[picked] then
      local back_to_list = inspect_table(ctx, root, by_name[picked], tables, by_name, opts, true)
      if not back_to_list then
        return
      end
    else
      return
    end
  end
end

local function action_schema_columns(ctx, opts)
  local root, _, err = project.current_rails_root(ctx)
  if not root then
    notify_error("Rails: Search Columns", err)
    return
  end

  local tables, source_path, load_err = schema.load(root)
  if not tables then
    notify_error("Rails: Search Columns", load_err)
    return
  end

  local by_name = index_tables(tables)
  local cols = schema.search_columns(tables)
  local items = {}
  local by_id = {}

  for i = 1, #cols do
    local entry = cols[i]
    local c = entry.column
    local id = entry.table_name .. "." .. c.name
    by_id[id] = entry
    local parts = {}
    if not c.nullable then
      parts[#parts + 1] = "NOT NULL"
    end
    if c.default then
      parts[#parts + 1] = "default=" .. c.default
    end
    if c.comment and c.comment ~= "" then
      parts[#parts + 1] = c.comment
    end
    if entry.table_comment and entry.table_comment ~= "" then
      parts[#parts + 1] = "[" .. entry.table_comment .. "]"
    end
    items[#items + 1] = {
      id = id,
      title = id,
      subtitle = #parts > 0 and table.concat(parts, " · ") or "(nullable)",
      icon = "tag",
      detail = c.type,
    }
  end

  local source_base = source_path:match("([^/]+)$") or source_path
  while true do
    local picked = rex.ui.pick({
      title = string.format("Rails Columns: %d across %d tables (%s)", #cols, #tables, source_base),
      placeholder = "Filter by table.column or comment...",
      items = cap_items(items),
    })
    if not picked or not by_id[picked] then
      return
    end
    local back = inspect_table(ctx, root, by_id[picked].table, tables, by_name, opts, true)
    if not back then
      return
    end
  end
end

local function action_rspec_related(ctx, opts)
  local root, _, err = project.current_rails_root(ctx)
  if not root then
    notify_error("Rails: Run Related RSpec", err)
    return
  end

  local wt_specs, wt_changed, git_err = rspec.find_related_specs(root)
  if git_err then
    notify_error("Rails: Run Related RSpec", git_err)
    return
  end

  local branch_specs, branch_changed, base_ref = rspec.find_branch_diff_specs(root)

  local rspec_cmd = get_rspec_cmd(opts)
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

  local picked = rex.ui.pick({
    title = title,
    placeholder = "Pick spec(s) to run in a split pane...",
    items = cap_items(items),
  })
  if not picked then
    return
  end

  local function quote_list(list)
    local q = {}
    for i = 1, #list do
      q[i] = runner.shell_quote(list[i])
    end
    return table.concat(q, " ")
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

  run_rspec_command(ctx, root, cmd, label, opts)
end

local function action_rspec_file(ctx, opts)
  local root, _, err = project.current_rails_root(ctx)
  if not root then
    notify_error("Rails: Run RSpec File", err)
    return
  end

  local all_specs = rspec.list_all_specs(root)
  if #all_specs == 0 then
    notify_error("Rails: Run RSpec File", "No *_spec.rb files found under spec/ in " .. root)
    return
  end

  local rspec_cmd = get_rspec_cmd(opts)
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

  local picked = rex.ui.pick({
    title = string.format("Rails RSpec Files (%d)", #all_specs),
    placeholder = "Fuzzy-search spec file to run...",
    items = cap_items(items),
  })
  if not picked then
    return
  end

  if picked == "__last__" and last then
    run_rspec_command(ctx, root, last.cmd, last.label, opts)
  else
    local cmd = rspec_cmd .. " " .. runner.shell_quote(picked)
    local label = picked:match("([^/]+)$") or "rspec"
    run_rspec_command(ctx, root, cmd, label, opts)
  end
end

local function action_rspec_failed(ctx, opts)
  local root, _, err = project.current_rails_root(ctx)
  if not root then
    notify_error("Rails: Rerun Failed RSpec", err)
    return
  end
  local rspec_cmd = get_rspec_cmd(opts)
  run_rspec_command(ctx, root, rspec_cmd .. " --only-failures", "rspec --only-failures", opts)
end

local function action_related(ctx, opts)
  local root, _, err = project.current_rails_root(ctx)
  if not root then
    notify_error("Rails: Jump to Related", err)
    return
  end

  local sources = related.list_sources(root)
  if #sources == 0 then
    notify_error("Rails: Jump to Related", "No Ruby files found under app/ or lib/ in " .. root)
    return
  end

  -- Prioritize git-modified files at the top so the file you're working on is 1 keystroke away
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

  local editor_label = get_editor_label(opts)
  local rspec_cmd = get_rspec_cmd(opts)
  local tables = schema.load(root)
  local by_name = tables and index_tables(tables) or {}

  while true do
    local picked_src = rex.ui.pick({
      title = string.format("Rails: Jump to Related (%d files)", #sources),
      placeholder = "Pick a model, controller, spec, or factory...",
      items = cap_items(items),
    })
    if not picked_src then
      return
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
      local choice, why = rex.ui.pick({
        title = "Related to " .. picked_src,
        placeholder = "Jump to related file, schema, or run spec... (Esc to go back)",
        items = cap_items(pick_items),
      })
      if not choice then
        if why == nil or why == "cancelled" then
          break
        end
        return
      elseif choice == "__back__" then
        break
      elseif choice:sub(1, 5) == "open:" then
        open_file(ctx, root, root .. "/" .. choice:sub(6), opts)
        return
      elseif choice:sub(1, 4) == "run:" then
        local sp = choice:sub(5)
        run_rspec_command(ctx, root, rspec_cmd .. " " .. runner.shell_quote(sp), sp:match("([^/]+)$") or "rspec", opts)
        return
      elseif choice:sub(1, 7) == "schema:" then
        local tname = choice:sub(8)
        if by_name[tname] then
          local back = inspect_table(ctx, root, by_name[tname], tables, by_name, opts, true)
          if not back then
            return
          end
        end
      end
    end
  end
end

local function action_migrations(ctx, opts)
  local root, _, err = project.current_rails_root(ctx)
  if not root then
    notify_error("Rails: Migrations", err)
    return
  end

  local list = migrations.list(root)
  if #list == 0 then
    notify_error("Rails: Migrations", "No migration files found in db/migrate/ under " .. root)
    return
  end

  local pending_count = 0
  for i = 1, #list do
    if list[i].pending then
      pending_count = pending_count + 1
    end
  end

  local rails_bin = rails_bin_for(root)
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
  items[#items + 1] = {
    id = "__test_prepare__",
    title = "Run db:test:prepare",
    subtitle = rails_bin .. " db:test:prepare",
    icon = "database",
    detail = "test db",
  }

  local by_ver = {}
  for i = 1, #list do
    local m = list[i]
    by_ver[m.version] = m
    items[#items + 1] = {
      id = "mig:" .. m.version,
      title = (m.pending and "[PENDING] " or "") .. m.name,
      subtitle = m.rel_path,
      icon = "document",
      detail = m.pending and "PENDING" or m.version,
    }
  end

  local title = pending_count > 0
    and string.format("Rails Migrations: %d total (%d pending)", #list, pending_count)
    or string.format("Rails Migrations: %d total (all applied)", #list)
  local editor_label = get_editor_label(opts)

  while true do
    local picked = rex.ui.pick({
      title = title,
      placeholder = "Filter migrations by name or version...",
      items = cap_items(items),
    })
    if not picked then
      return
    end

    if picked == "__migrate__" then
      open_split(ctx, root, opts, { cmd = rails_bin .. " db:migrate", label = "db:migrate", keep_open = true })
      return
    elseif picked == "__test_prepare__" then
      open_split(ctx, root, opts, { cmd = rails_bin .. " db:test:prepare", label = "db:test:prepare", keep_open = true })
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
    elseif action == "__back__" then
      -- loop returns to migration list
    elseif action == "open" then
      open_file(ctx, root, mig.abs_path, opts)
      return
    elseif action == "leaf" then
      open_file(ctx, root, mig.abs_path, opts, { mode = "leaf" })
      return
    elseif action == "up" then
      open_split(ctx, root, opts, { cmd = rails_bin .. " db:migrate:up VERSION=" .. mig.version, label = "migrate:up", keep_open = true })
      return
    elseif action == "down" then
      open_split(ctx, root, opts, { cmd = rails_bin .. " db:migrate:down VERSION=" .. mig.version, label = "migrate:down", keep_open = true })
      return
    elseif action == "redo" then
      open_split(ctx, root, opts, { cmd = rails_bin .. " db:migrate:redo VERSION=" .. mig.version, label = "migrate:redo", keep_open = true })
      return
    elseif action == "copy" then
      runner.copy_to_clipboard(mig.version)
      return
    end
  end
end

local function action_gem_source(ctx, opts)
  local root, _, err = project.current_rails_root(ctx)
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

  local editor_label = get_editor_label(opts)
  while true do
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
      elseif action == "__back__" then
        -- loop returns to gem list
      elseif action == "editor" then
        open_file(ctx, root, gem_path, opts, { cwd = gem_path })
        return
      elseif action == "shell" then
        open_split(ctx, root, opts, { cwd = gem_path, label = gem_name })
        return
      elseif action == "copy" then
        runner.copy_to_clipboard(gem_path)
        return
      elseif action:sub(1, 5) == "leaf:" then
        open_file(ctx, root, action:sub(6), opts, { cwd = gem_path, mode = "leaf" })
        return
      end
    end
  end
end

local function action_run_anything(ctx, opts)
  local root, _, err = project.current_rails_root(ctx)
  if not root then
    notify_error("Rails: Run Anything", err)
    return
  end

  local rails_bin = rails_bin_for(root)
  local rspec_cmd = get_rspec_cmd(opts)
  local items = {
    { id = "console", title = "Rails Console", subtitle = rails_bin .. " console", icon = "terminal", detail = "repl" },
    { id = "routes_grep", title = "Search Routes (grep)…", subtitle = rails_bin .. " routes -g <pattern>", icon = "globe", detail = "routes" },
    { id = "migrate_status", title = "DB Migrate Status", subtitle = rails_bin .. " db:migrate:status", icon = "database", detail = "db" },
    { id = "migrate", title = "DB Migrate", subtitle = rails_bin .. " db:migrate", icon = "database", detail = "db" },
    { id = "rollback", title = "DB Rollback (1 step)", subtitle = rails_bin .. " db:rollback", icon = "database", detail = "db" },
    { id = "test_prepare", title = "DB Test Prepare", subtitle = rails_bin .. " db:test:prepare", icon = "database", detail = "db" },
    { id = "rspec_failed", title = "RSpec (--only-failures)", subtitle = rspec_cmd .. " --only-failures", icon = "code", detail = "test" },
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
    run_rspec_command(ctx, root, rspec_cmd .. " --only-failures", "rspec --only-failures", opts)
    return
  elseif picked == "rubocop_changed" then
    local rb_files, rb_err = rspec.find_changed_ruby_files(root)
    if rb_err then
      notify_error("Rails: RuboCop", rb_err)
      return
    end
    if #rb_files == 0 then
      notify_error("Rails: RuboCop", "No modified or untracked .rb files in working tree.")
      return
    end
    local quoted = {}
    for i = 1, #rb_files do
      quoted[i] = runner.shell_quote(rb_files[i])
    end
    local rubocop_cmd = opts.rubocop_cmd or "bundle exec rubocop"
    cmd = rubocop_cmd .. " " .. table.concat(quoted, " ")
    label = "rubocop (" .. tostring(#rb_files) .. ")"
  elseif picked == "bin_dev" then
    cmd, label, keep_open, reuse_label = "bin/dev", "bin/dev", false, true
  end

  if cmd then
    open_split(ctx, root, opts, {
      cmd = cmd,
      label = label,
      keep_open = keep_open,
      reuse_label = reuse_label,
    })
  end
end

---Register rex-rails Command Palette actions (and optional keybindings) in Rex's `init.lua`.
---@param opts? { editor?: string, frex_viewer?: boolean, shell?: string, shell_args?: string[], rspec_cmd?: string, rubocop_cmd?: string, split_direction?: string, keybindings?: table<string, string> }
function M.setup(opts, _ctx)
  opts = opts or {}

  rex.action({
    name = "rails_schema",
    title = "Rails: Schema Inspector…",
    category = "Rails",
    description = "Search tables, columns, indexes, foreign keys, and reverse refs in db/schema.rb or db/structure.sql",
    keywords = "schema schemainspector db table column structure.sql schema.rb rails",
    run = function(ctx) action_schema(ctx, opts) end,
  })

  rex.action({
    name = "rails_schema_columns",
    title = "Rails: Search Columns…",
    category = "Rails",
    description = "Search columns and comments across every table in the schema and jump straight into the table inspector",
    keywords = "column columns schema db field search rails",
    run = function(ctx) action_schema_columns(ctx, opts) end,
  })

  rex.action({
    name = "rails_rspec_related",
    title = "Rails: Run Related RSpec…",
    category = "Rails",
    description = "Map working-tree or branch-diff git files to matching RSpec files and run them in a split pane",
    keywords = "rspec test spec related branch rails",
    run = function(ctx) action_rspec_related(ctx, opts) end,
  })

  rex.action({
    name = "rails_rspec_file",
    title = "Rails: Run RSpec File…",
    category = "Rails",
    description = "Fuzzy-search all spec/**/*_spec.rb files (or rerun last RSpec) in a split pane",
    keywords = "rspec test spec file search run rails",
    run = function(ctx) action_rspec_file(ctx, opts) end,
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
    name = "rails_related",
    title = "Rails: Jump to Related…",
    category = "Rails",
    description = "Navigate between Model, Controller, Specs, Factory, Views, and Schema for any Rails file",
    keywords = "related jump goto model controller factory view spec rails",
    run = function(ctx) action_related(ctx, opts) end,
  })

  rex.action({
    name = "rails_migrations",
    title = "Rails: Migrations…",
    category = "Rails",
    description = "Browse db/migrate files with zero-boot pending detection and run migrate up/down/redo",
    keywords = "migration migrate pending db schema version rails",
    run = function(ctx) action_migrations(ctx, opts) end,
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
    description = "Quick launcher for rails console, routes, migrations, db:test:prepare, rubocop, and bin/dev",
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

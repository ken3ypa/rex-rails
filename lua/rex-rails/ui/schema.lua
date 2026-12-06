local migrations = require("rex-rails.migrations")
local model = require("rex-rails.model")
local project = require("rex-rails.project")
local runner = require("rex-rails.runner")
local schema = require("rex-rails.schema")
local common = require("rex-rails.ui.common")

local M = {}

local function resolve_assoc_target(assoc, by_name)
  if not assoc or not assoc.target_tables then
    return nil
  end
  for i = 1, #assoc.target_tables do
    local t = assoc.target_tables[i]
    if by_name[t] then
      return t
    end
  end
  return nil
end

local function show_table_migrations(ctx, root, tbl, opts)
  local hits = migrations.find_for_table(root, tbl.name)
  if #hits == 0 then
    common.notify_error("Migrations for `" .. tbl.name .. "`", "No migration files referencing `" .. tbl.name .. "` found in db/migrate/.")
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

  local picked, why = common.pick({
    title = string.format("Migrations for `%s` (%d)", tbl.name, #hits),
    placeholder = "Pick a migration to open at the matching line... (Esc to go back)",
    items = items,
  })
  if not picked then
    return why == nil or why == "cancelled"
  end
  if picked == "__back__" then
    return true
  end
  local chosen = by_id[picked]
  if chosen then
    common.open_file(ctx, root, chosen.abs_path, opts, { line = chosen.line })
  end
  return false
end

function M.inspect_table(ctx, root, start_tbl, tables, by_name, opts, allow_back_to_list)
  local current = start_tbl
  local history = {}
  local status_note = nil

  while current do
    local items = {}
    local editor_label = common.get_editor_label(opts)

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

    local model_info = model.inspect_for_table(root, current.name)
    local models = model_info.files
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
    local has_rel_targets = #current.foreign_keys > 0
    if not has_rel_targets and model_info.associations then
      for i = 1, #model_info.associations do
        if resolve_assoc_target(model_info.associations[i], by_name) then
          has_rel_targets = true
          break
        end
      end
    end
    if has_rel_targets then
      items[#items + 1] = {
        id = "copy_md_rels",
        title = "Copy Markdown (+ related tables)",
        subtitle = "Include FK and model association target tables for AI agent context",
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
      local enum_info = model_info.enums[c.name]
      if enum_info and enum_info.summary then
        flags[#flags + 1] = "enum: " .. enum_info.summary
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

    local assoc_by_id = {}
    for i = 1, #model_info.associations do
      local a = model_info.associations[i]
      local target = resolve_assoc_target(a, by_name)
      local id = "assoc:" .. i
      assoc_by_id[id] = { assoc = a, target = target }
      local extra = {}
      if a.polymorphic then
        extra[#extra + 1] = "polymorphic"
      end
      if a.through then
        extra[#extra + 1] = "through :" .. a.through
      end
      if a.class_name then
        extra[#extra + 1] = "class_name=" .. a.class_name
      end
      local sub
      if target then
        sub = "Jump to table `" .. target .. "`" .. (#extra > 0 and (" (" .. table.concat(extra, ", ") .. ")") or "")
      else
        sub = (#extra > 0 and (table.concat(extra, ", ") .. " · ") or "") .. "Open model definition"
      end
      items[#items + 1] = {
        id = id,
        title = "Model " .. a.kind .. " :" .. a.name .. (target and (" -> " .. target) or ""),
        subtitle = sub,
        icon = target and "link" or "code",
        detail = target and "assoc" or "model",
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

    local choice, why = common.pick({
      title = title,
      placeholder = "Filter columns, indexes, FKs, or pick an action... (Esc to go back)",
      items = items,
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
      common.open_file(ctx, root, current.source, opts, { line = current.line })
      return false
    elseif choice == "open_schema_leaf" then
      common.open_file(ctx, root, current.source, opts, { mode = "leaf" })
      return false
    elseif choice == "table_migrations" then
      local go_back = show_table_migrations(ctx, root, current, opts)
      if not go_back then
        return false
      end
    elseif choice == "copy_md" then
      local md = schema.format_markdown(current, model_info)
      local copied, tool = runner.copy_to_clipboard(md)
      status_note = copied and ("copied Markdown via " .. tool) or "clipboard failed"
    elseif choice == "copy_md_rels" then
      local md = schema.format_markdown_with_relations(current, by_name, model_info)
      local copied, tool = runner.copy_to_clipboard(md)
      status_note = copied and ("copied Markdown + relations via " .. tool) or "clipboard failed"
    elseif choice:sub(1, 6) == "model:" then
      common.open_file(ctx, root, choice:sub(7), opts)
      return false
    elseif choice:sub(1, 4) == "col:" then
      local col_name = choice:sub(5)
      local copied = runner.copy_to_clipboard(col_name)
      status_note = copied and ("copied `" .. col_name .. "`") or "clipboard failed"
    elseif choice:sub(1, 4) == "idx:" then
      local idx_num = tonumber(choice:sub(5))
      local idx = idx_num and current.indexes[idx_num] or nil
      if idx and idx.line then
        common.open_file(ctx, root, current.source, opts, { line = idx.line })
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
    elseif assoc_by_id[choice] then
      local entry = assoc_by_id[choice]
      if entry.target and by_name[entry.target] then
        history[#history + 1] = current
        current = by_name[entry.target]
      elseif entry.assoc and entry.assoc.source_file then
        common.open_file(ctx, root, entry.assoc.source_file, opts, { line = entry.assoc.line })
        return false
      end
    end
  end
  return false
end

function M.action_schema(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Schema Inspector", err)
    return
  end
  opts = common.resolve_opts(opts, root)

  local sources = schema.list_sources(root)
  if #sources == 0 then
    common.notify_error("Rails: Schema Inspector", "Neither db/schema.rb nor db/structure.sql found in " .. root)
    return
  end

  local active_source = sources[1]

  while true do
    local tables, source_path, load_err = schema.load(root, active_source)
    if not tables then
      common.notify_error("Rails: Schema Inspector", load_err)
      return
    end

    local by_name = common.index_tables(tables)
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
    items[#items + 1] = {
      id = "__reload_schema__",
      title = "Reload schema (clear cache)",
      subtitle = "Re-parse " .. (source_path:sub(#root + 2)),
      icon = "gear",
      detail = "reload",
    }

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
    local picked = common.pick({
      title = string.format("Rails Schema: %d tables (%s)%s", #tables, source_base, common.root_suffix(root, from_sibling)),
      placeholder = "Filter tables by name or comment...",
      items = items,
    })
    if not picked then
      return
    end

    if picked == "__reload_schema__" then
      schema.clear_cache()
      sources = schema.list_sources(root)
    elseif picked == "__switch_source__" then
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
      local back_to_list = M.inspect_table(ctx, root, by_name[picked], tables, by_name, opts, true)
      if not back_to_list then
        return
      end
    else
      return
    end
  end
end

function M.action_schema_columns(ctx, opts)
  local root, _, err, from_sibling = project.current_rails_root(ctx)
  if not root then
    common.notify_error("Rails: Search Columns", err)
    return
  end
  opts = common.resolve_opts(opts, root)

  local tables, source_path, load_err = schema.load(root)
  if not tables then
    common.notify_error("Rails: Search Columns", load_err)
    return
  end

  local by_name = common.index_tables(tables)
  local cols = schema.search_columns(tables)
  local items = {}
  local by_id = {}

  for i = 1, #cols do
    local entry = cols[i]
    local c = entry.column
    local id = entry.table_name .. "." .. c.name
    by_id[id] = entry
    local parts = {}
    if c.primary_key then
      parts[#parts + 1] = "PK"
    end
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
    local picked = common.pick({
      title = string.format("Rails Columns: %d across %d tables (%s)%s", #cols, #tables, source_base, common.root_suffix(root, from_sibling)),
      placeholder = "Filter by table.column or comment...",
      items = items,
    })
    if not picked or not by_id[picked] then
      return
    end
    local back = M.inspect_table(ctx, root, by_id[picked].table, tables, by_name, opts, true)
    if not back then
      return
    end
  end
end

return M

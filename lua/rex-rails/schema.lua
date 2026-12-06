local project = require("rex-rails.project")

local M = {}

local parse_cache = {}

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function unquote_sql(s)
  if not s then
    return nil
  end
  s = trim(s)
  if s:sub(1, 1) == "`" and s:sub(-1) == "`" then
    return s:sub(2, -2)
  end
  if s:sub(1, 1) == '"' and s:sub(-1) == '"' then
    return s:sub(2, -2)
  end
  return s
end

local function strip_schema_prefix(raw)
  if not raw then
    return nil
  end
  local last = raw:match("%.([^%.]+)$") or raw
  return unquote_sql(last)
end

---Extract a SQL single-quoted literal starting at `quote_pos`, unescaping `''` and `\'`.
---@param s string
---@param quote_pos integer
---@return string?
---@return integer?
local function extract_sql_string(s, quote_pos)
  if not quote_pos or s:sub(quote_pos, quote_pos) ~= "'" then
    return nil, nil
  end
  local buf = {}
  local i = quote_pos + 1
  local len = #s
  while i <= len do
    local ch = s:sub(i, i)
    if ch == "\\" and i < len then
      local nxt = s:sub(i + 1, i + 1)
      if nxt == "'" or nxt == "\\" then
        buf[#buf + 1] = nxt
        i = i + 2
      else
        buf[#buf + 1] = ch
        i = i + 1
      end
    elseif ch == "'" then
      if s:sub(i + 1, i + 1) == "'" then
        buf[#buf + 1] = "'"
        i = i + 2
      else
        return table.concat(buf), i
      end
    else
      buf[#buf + 1] = ch
      i = i + 1
    end
  end
  return nil, nil
end

---Extract the substring inside balanced parentheses starting at `open_pos`.
---@param s string
---@param open_pos integer
---@return string?
---@return integer?
local function extract_balanced_parens(s, open_pos)
  if not open_pos or s:sub(open_pos, open_pos) ~= "(" then
    return nil, nil
  end
  local depth = 0
  local quote = nil
  local i = open_pos
  local len = #s
  while i <= len do
    local ch = s:sub(i, i)
    if quote then
      if ch == "\\" and i < len then
        i = i + 2
      elseif ch == quote then
        if quote == "'" and s:sub(i + 1, i + 1) == "'" then
          i = i + 2
        else
          quote = nil
          i = i + 1
        end
      else
        i = i + 1
      end
    else
      if ch == "'" or ch == '"' or ch == "`" then
        quote = ch
      elseif ch == "(" then
        depth = depth + 1
      elseif ch == ")" then
        depth = depth - 1
        if depth == 0 then
          return s:sub(open_pos + 1, i - 1), i
        end
      end
      i = i + 1
    end
  end
  return nil, nil
end

---Split a SQL column/expression list by top-level commas (ignoring commas inside parens or quotes).
---@param s string
---@return string[]
local function split_top_level_commas(s)
  local out = {}
  local depth = 0
  local quote = nil
  local start = 1
  local i = 1
  local len = #s
  while i <= len do
    local ch = s:sub(i, i)
    if quote then
      if ch == "\\" and i < len then
        i = i + 2
      elseif ch == quote then
        quote = nil
        i = i + 1
      else
        i = i + 1
      end
    else
      if ch == "'" or ch == '"' or ch == "`" then
        quote = ch
      elseif ch == "(" then
        depth = depth + 1
      elseif ch == ")" then
        depth = depth - 1
      elseif ch == "," and depth == 0 then
        local part = unquote_sql(s:sub(start, i - 1))
        if part and part ~= "" then
          out[#out + 1] = part
        end
        start = i + 1
      end
      i = i + 1
    end
  end
  local tail = unquote_sql(s:sub(start))
  if tail and tail ~= "" then
    out[#out + 1] = tail
  end
  return out
end

---Extract a Ruby keyword option value (`key: ...`) from a schema.rb line.
---Supports double/single quoted strings with escapes, lambdas (`-> { ... }`), symbols, and bare values.
---@param line string
---@param key string
---@return string?
local function extract_ruby_option(line, key)
  local _, val_start = line:find("[,%s%(]" .. key .. ":%s*")
  if not val_start then
    _, val_start = line:find("^%s*" .. key .. ":%s*")
  end
  if not val_start then
    return nil
  end
  local pos = val_start + 1
  local first = line:sub(pos, pos)
  if first == '"' or first == "'" then
    local buf = {}
    local i = pos + 1
    local len = #line
    while i <= len do
      local ch = line:sub(i, i)
      if ch == "\\" and i < len then
        buf[#buf + 1] = line:sub(i + 1, i + 1)
        i = i + 2
      elseif ch == first then
        return table.concat(buf)
      else
        buf[#buf + 1] = ch
        i = i + 1
      end
    end
    return nil
  end
  if first == "[" then
    local depth = 0
    local quote = nil
    local i = pos
    local len = #line
    while i <= len do
      local ch = line:sub(i, i)
      if quote then
        if ch == "\\" and i < len then
          i = i + 2
        elseif ch == quote then
          quote = nil
          i = i + 1
        else
          i = i + 1
        end
      else
        if ch == '"' or ch == "'" then
          quote = ch
        elseif ch == "[" then
          depth = depth + 1
        elseif ch == "]" then
          depth = depth - 1
          if depth == 0 then
            return line:sub(pos, i)
          end
        end
        i = i + 1
      end
    end
    return nil
  end
  if line:sub(pos, pos + 1) == "->" then
    local brace_open = line:find("{", pos + 2, true)
    if brace_open then
      local depth = 0
      local quote = nil
      local i = brace_open
      local len = #line
      while i <= len do
        local ch = line:sub(i, i)
        if quote then
          if ch == "\\" and i < len then
            i = i + 2
          elseif ch == quote then
            quote = nil
            i = i + 1
          else
            i = i + 1
          end
        else
          if ch == '"' or ch == "'" then
            quote = ch
          elseif ch == "{" then
            depth = depth + 1
          elseif ch == "}" then
            depth = depth - 1
            if depth == 0 then
              return line:sub(pos, i)
            end
          end
          i = i + 1
        end
      end
    end
  end
  local bare = line:sub(pos):match("^([^,%s%)]+)")
  return bare
end

local function parse_ruby_array_items(raw)
  local out = {}
  if type(raw) ~= "string" then
    return out
  end
  for item in raw:gmatch('["\']([^"\']+)["\']') do
    out[#out + 1] = item
  end
  if #out == 0 then
    for sym in raw:gmatch(":([%w_]+)") do
      out[#out + 1] = sym
    end
  end
  return out
end

local function escape_md_cell(s)
  if not s then
    return ""
  end
  return tostring(s):gsub("|", "\\|"):gsub("[\r\n]+", " ")
end

local function populate_referenced_by(tables, by_name)
  for i = 1, #tables do
    tables[i].referenced_by = {}
  end
  for i = 1, #tables do
    local t = tables[i]
    for j = 1, #t.foreign_keys do
      local fk = t.foreign_keys[j]
      local target = by_name[fk.to_table]
      if target then
        target.referenced_by[#target.referenced_by + 1] = {
          from_table = t.name,
          column = fk.column,
        }
      end
    end
  end
  for i = 1, #tables do
    table.sort(tables[i].referenced_by, function(a, b)
      if a.from_table ~= b.from_table then
        return a.from_table < b.from_table
      end
      return (a.column or "") < (b.column or "")
    end)
  end
end

local MAX_EXACT_FP_BYTES = 8 * 1024 * 1024

local function file_fingerprint(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local size = f:seek("end") or 0
  f:seek("set", 0)
  if size <= MAX_EXACT_FP_BYTES then
    local content = f:read("*a") or ""
    f:close()
    return tostring(size) .. "\0" .. content
  end
  local h1 = 5381
  local h2 = 2166136261
  while true do
    local chunk = f:read(65536)
    if not chunk then
      break
    end
    local clen = #chunk
    h1 = (h1 * 33 + clen) % 2147483647
    for i = 1, clen, 16 do
      local b = chunk:byte(i)
      h1 = (h1 * 33 + b) % 2147483647
      h2 = (h2 * 16777619 + b) % 2147483647
    end
  end
  f:close()
  return string.format("%d:%d:%d", size, h1, h2)
end

local function add_unique_index_entry(tbl, name, cols, unique, line_no)
  tbl.indexes[#tbl.indexes + 1] = {
    name = name,
    columns = cols,
    unique = unique == true,
    line = line_no,
  }
end

local function continues_ruby_stmt(s)
  local stripped = s:gsub("%s+$", "")
  return stripped:sub(-1) == "," or stripped:sub(-1) == "\\"
end

local function process_schema_rb_table_stmt(current, current_pk_set, stmt, stmt_line)
  local idx_cols = stmt:match("^%s*t%.index%s+%[(.-)%]")
  local idx_single = not idx_cols and stmt:match('^%s*t%.index%s+["\']([^"\']+)["\']') or nil
  if idx_cols or idx_single then
    local cols = {}
    if idx_cols then
      for c in idx_cols:gmatch('["\']([^"\']+)["\']') do
        cols[#cols + 1] = c
      end
    else
      cols[1] = idx_single
    end
    add_unique_index_entry(
      current,
      extract_ruby_option(stmt, "name") or ("idx_" .. table.concat(cols, "_")),
      cols,
      stmt:find("unique:%s*true") ~= nil,
      stmt_line
    )
    return
  end

  if stmt:match("^%s*t%.timestamps%s*$") or stmt:match("^%s*t%.timestamps[%s%(]") then
    local nullable = stmt:find("null:%s*false") == nil
    current.columns[#current.columns + 1] = {
      name = "created_at",
      type = "datetime",
      nullable = nullable,
      default = nil,
      comment = nil,
    }
    current.columns[#current.columns + 1] = {
      name = "updated_at",
      type = "datetime",
      nullable = nullable,
      default = nil,
      comment = nil,
    }
    return
  end

  local col_type, col_name = stmt:match('^%s*t%.([%w_]+)%s+"([^"]+)"')
  if not col_type then
    col_type, col_name = stmt:match("^%s*t%.([%w_]+)%s+'([^']+)'")
  end
  if col_type and col_name and col_type ~= "index" and col_type ~= "check_constraint" then
    current.columns[#current.columns + 1] = {
      name = col_name,
      type = col_type,
      nullable = stmt:find("null:%s*false") == nil,
      default = extract_ruby_option(stmt, "default"),
      comment = extract_ruby_option(stmt, "comment"),
      primary_key = current_pk_set and current_pk_set[col_name] == true or nil,
    }
  end
end

---Parse Rails `db/schema.rb` into structured tables, columns, indexes, foreign keys, and reverse refs.
---@param path string
---@return table[]? tables
---@return string? err
function M.parse_schema_rb(path)
  local f, err = io.open(path, "r")
  if not f then
    return nil, err
  end

  local tables = {}
  local by_name = {}
  local current = nil
  local current_pk_set = nil
  local current_pk_list = nil
  local pending_stmt = nil
  local pending_line = nil
  local line_no = 0

  local function flush_top_level(stmt, stmt_line)
    local tname = stmt:match('^%s*create_table%s+"([^"]+)"')
      or stmt:match("^%s*create_table%s+'([^']+)'")
    if tname then
      local id_opt = extract_ruby_option(stmt, "id")
      local pk_opt = extract_ruby_option(stmt, "primary_key")
      local cols = {}
      current_pk_set = nil
      current_pk_list = nil

      if pk_opt and pk_opt:match("^%[") then
        local pk_cols = parse_ruby_array_items(pk_opt)
        if #pk_cols > 0 then
          current_pk_set = {}
          current_pk_list = pk_cols
          for i = 1, #pk_cols do
            current_pk_set[pk_cols[i]] = true
          end
        end
      elseif id_opt ~= "false" then
        local id_type = "bigint"
        if id_opt and id_opt ~= "" then
          id_type = id_opt:gsub("^:", "")
        end
        local pk_name = (pk_opt and pk_opt ~= "") and pk_opt or "id"
        cols[1] = {
          name = pk_name,
          type = id_type,
          nullable = false,
          default = nil,
          comment = nil,
          primary_key = true,
          implicit = true,
        }
      end
      current = {
        name = tname,
        comment = extract_ruby_option(stmt, "comment"),
        line = stmt_line,
        source = path,
        columns = cols,
        indexes = {},
        foreign_keys = {},
        referenced_by = {},
      }
      tables[#tables + 1] = current
      by_name[tname] = current
      return
    end

    local fk_from, fk_to = stmt:match('^%s*add_foreign_key%s+["\']([^"\']+)["\'],%s*["\']([^"\']+)["\']')
    if fk_from and fk_to and by_name[fk_from] then
      local fk_col = extract_ruby_option(stmt, "column")
      if not fk_col or fk_col == "" then
        fk_col = project.singularize(fk_to) .. "_id"
      end
      by_name[fk_from].foreign_keys[#by_name[fk_from].foreign_keys + 1] = {
        to_table = fk_to,
        column = fk_col,
        line = stmt_line,
      }
      return
    end

    local idx_tbl, idx_cols_bracket = stmt:match('^%s*add_index%s+["\']([^"\']+)["\'],%s*%[(.-)%]')
    local idx_single_col = nil
    if not idx_tbl then
      idx_tbl, idx_single_col = stmt:match('^%s*add_index%s+["\']([^"\']+)["\'],%s*["\']([^"\']+)["\']')
    end
    if idx_tbl and by_name[idx_tbl] then
      local cols = {}
      if idx_cols_bracket then
        for c in idx_cols_bracket:gmatch('["\']([^"\']+)["\']') do
          cols[#cols + 1] = c
        end
      elseif idx_single_col then
        cols[1] = idx_single_col
      end
      if #cols > 0 then
        add_unique_index_entry(
          by_name[idx_tbl],
          extract_ruby_option(stmt, "name") or ("idx_" .. table.concat(cols, "_")),
          cols,
          stmt:find("unique:%s*true") ~= nil,
          stmt_line
        )
      end
    end
  end

  for line in f:lines() do
    line_no = line_no + 1
    if not current then
      if pending_stmt then
        pending_stmt = pending_stmt .. " " .. trim(line)
        if not continues_ruby_stmt(line) then
          flush_top_level(pending_stmt, pending_line)
          pending_stmt = nil
          pending_line = nil
        end
      elseif continues_ruby_stmt(line) and (
        line:match("^%s*create_table%s+")
        or line:match("^%s*add_foreign_key%s+")
        or line:match("^%s*add_index%s+")
      ) then
        pending_stmt = line
        pending_line = line_no
      else
        flush_top_level(line, line_no)
      end
    else
      if pending_stmt then
        pending_stmt = pending_stmt .. " " .. trim(line)
        if not continues_ruby_stmt(line) then
          process_schema_rb_table_stmt(current, current_pk_set, pending_stmt, pending_line)
          pending_stmt = nil
          pending_line = nil
        end
      elseif line:match("^%s*end%s*$") then
        if current_pk_list and #current_pk_list > 0 then
          add_unique_index_entry(current, "PRIMARY", current_pk_list, true, current.line)
        end
        current = nil
        current_pk_set = nil
        current_pk_list = nil
      elseif continues_ruby_stmt(line) and line:match("^%s*t%.") then
        pending_stmt = line
        pending_line = line_no
      else
        process_schema_rb_table_stmt(current, current_pk_set, line, line_no)
      end
    end
  end

  if pending_stmt then
    if current then
      process_schema_rb_table_stmt(current, current_pk_set, pending_stmt, pending_line)
    else
      flush_top_level(pending_stmt, pending_line)
    end
  end

  f:close()
  populate_referenced_by(tables, by_name)
  table.sort(tables, function(a, b) return a.name < b.name end)
  return tables, nil
end

local function split_top_level_raw(s)
  local out = {}
  local depth = 0
  local quote = nil
  local start = 1
  local i = 1
  local len = #s
  while i <= len do
    local ch = s:sub(i, i)
    if quote then
      if ch == "\\" and i < len then
        i = i + 2
      elseif ch == quote then
        if quote == "'" and s:sub(i + 1, i + 1) == "'" then
          i = i + 2
        else
          quote = nil
          i = i + 1
        end
      else
        i = i + 1
      end
    else
      if ch == "'" or ch == '"' or ch == "`" then
        quote = ch
      elseif ch == "(" then
        depth = depth + 1
      elseif ch == ")" then
        depth = depth - 1
      elseif ch == "," and depth == 0 then
        out[#out + 1] = s:sub(start, i - 1)
        start = i + 1
      end
      i = i + 1
    end
  end
  out[#out + 1] = s:sub(start)
  return out
end

local function parse_single_alter_part(tbl, part, line_no)
  local lpart = part:lower()

  local fk_start = lpart:find("foreign%s+key")
  if fk_start then
    local open_p = part:find("%(", fk_start)
    local fk_cols_str = open_p and extract_balanced_parens(part, open_p) or nil
    local ref_pos = lpart:match("references%s+()")
    local ref = ref_pos and part:sub(ref_pos):match("^([^%s%(;]+)") or nil
    if fk_cols_str and ref then
      local cols = split_top_level_commas(fk_cols_str)
      tbl.foreign_keys[#tbl.foreign_keys + 1] = {
        column = table.concat(cols, ", "),
        to_table = strip_schema_prefix(ref),
        line = line_no,
      }
    end
    return
  end

  local pk_start = lpart:find("primary%s+key")
  if pk_start then
    local open_p = part:find("%(", pk_start)
    local pk_cols_str = open_p and extract_balanced_parens(part, open_p) or nil
    if pk_cols_str then
      local cols = split_top_level_commas(pk_cols_str)
      add_unique_index_entry(tbl, "PRIMARY", cols, true, line_no)
    end
    return
  end

  local name_pos, uq_pos = lpart:match("add%s+constraint%s+()[^%s]+%s+unique%s*()")
  if name_pos and uq_pos then
    local uq_name = part:sub(name_pos):match("^([^%s]+)")
    local open_p = part:find("%(", uq_pos)
    local uq_cols_str = open_p and extract_balanced_parens(part, open_p) or nil
    if uq_name and uq_cols_str then
      add_unique_index_entry(tbl, unquote_sql(uq_name), split_top_level_commas(uq_cols_str), true, line_no)
    end
  end
end

local function parse_pg_alter_clause(tname, clause, by_name, line_no)
  local tbl = by_name[tname]
  if not tbl then
    return
  end
  local parts = split_top_level_raw(clause)
  for i = 1, #parts do
    parse_single_alter_part(tbl, parts[i], line_no)
  end
end

---Parse Rails `db/structure.sql` (MySQL backticks and PostgreSQL quoted/unquoted DDL).
---@param path string
---@return table[]? tables
---@return string? err
function M.parse_structure_sql(path)
  local f, err = io.open(path, "r")
  if not f then
    return nil, err
  end

  local tables = {}
  local by_name = {}
  local current = nil
  local pending_alter_table = nil
  local pending_alter_buf = nil
  local pending_alter_line = nil
  local line_no = 0

  for line in f:lines() do
    line_no = line_no + 1
    local lline = line:lower()
    if not current then
      if pending_alter_table then
        pending_alter_buf = pending_alter_buf .. " " .. trim(line)
        if line:find(";", 1, true) then
          parse_pg_alter_clause(pending_alter_table, pending_alter_buf, by_name, pending_alter_line)
          pending_alter_table = nil
          pending_alter_buf = nil
          pending_alter_line = nil
        end
      else
        local name_pos = lline:match("^%s*create%s+table%s+if%s+not%s+exists%s+()[^%s%(]+%s*%(")
          or lline:match("^%s*create%s+table%s+()[^%s%(]+%s*%(")
        if name_pos then
          local raw_name = line:sub(name_pos):match("^([^%s%(]+)")
          local clean = strip_schema_prefix(raw_name)
          if clean and clean ~= "" then
            current = {
              name = clean,
              comment = nil,
              line = line_no,
              source = path,
              columns = {},
              indexes = {},
              foreign_keys = {},
              referenced_by = {},
            }
            tables[#tables + 1] = current
            by_name[clean] = current
          end
        elseif lline:match("^%s*alter%s+table%s+") then
          local target_pos = lline:match("^%s*alter%s+table%s+only%s+()")
            or lline:match("^%s*alter%s+table%s+()")
          local alter_target = target_pos and line:sub(target_pos):match("^([^%s;]+)") or nil
          if alter_target then
            local tname = strip_schema_prefix(alter_target)
            if line:find(";", 1, true) then
              parse_pg_alter_clause(tname, line, by_name, line_no)
            else
              pending_alter_table = tname
              pending_alter_buf = trim(line)
              pending_alter_line = line_no
            end
          end
        elseif lline:match("^%s*comment%s+on%s+table%s+") then
          local tbl_pos, is_pos = lline:match("^%s*comment%s+on%s+table%s+()[^%s]+%s+is%s+()")
          if tbl_pos and is_pos then
            local raw_tbl = line:sub(tbl_pos):match("^([^%s]+)")
            local tname = strip_schema_prefix(raw_tbl)
            local txt = extract_sql_string(line, is_pos)
            if tname and by_name[tname] and txt and txt ~= "" then
              by_name[tname].comment = txt
            end
          end
        elseif lline:match("^%s*comment%s+on%s+column%s+") then
          local ref_pos, is_pos = lline:match("^%s*comment%s+on%s+column%s+()[^%s]+%s+is%s+()")
          if ref_pos and is_pos then
            local raw_ref = line:sub(ref_pos):match("^([^%s]+)")
            local txt = extract_sql_string(line, is_pos)
            local prefix, raw_col = nil, nil
            if raw_ref then
              prefix, raw_col = raw_ref:match("^(.+)%.([^%.]+)$")
            end
            if prefix and raw_col and txt and txt ~= "" then
              local tname = strip_schema_prefix(prefix)
              local cname = unquote_sql(raw_col)
              local tbl = tname and by_name[tname] or nil
              if tbl then
                for i = 1, #tbl.columns do
                  if tbl.columns[i].name == cname then
                    tbl.columns[i].comment = txt
                    break
                  end
                end
              end
            end
          end
        else
          local is_unique = false
          local rest_pos = lline:match("^%s*create%s+unique%s+index%s+()")
          if rest_pos then
            is_unique = true
          else
            rest_pos = lline:match("^%s*create%s+index%s+()")
          end
          if rest_pos then
            local rest = line:sub(rest_pos)
            local lrest = lline:sub(rest_pos)
            local skip = lrest:match("^concurrently%s+()")
            if skip then
              rest = rest:sub(skip)
              lrest = lrest:sub(skip)
            end
            skip = lrest:match("^if%s+not%s+exists%s+()")
            if skip then
              rest = rest:sub(skip)
              lrest = lrest:sub(skip)
            end
            local on_pos = lrest:match("^[^%s]+%s+on%s+()")
            if on_pos then
              local idx_name = rest:match("^([^%s]+)")
              local after_on = rest:sub(on_pos)
              local lafter_on = lrest:sub(on_pos)
              local only_skip = lafter_on:match("^only%s+()")
              if only_skip then
                after_on = after_on:sub(only_skip)
              end
              local on_tbl, after_tbl = after_on:match("^([^%s%(]+)(.*)$")
              local open_p = after_tbl and after_tbl:find("%(") or nil
              local cols_str = open_p and extract_balanced_parens(after_tbl, open_p) or nil
              if idx_name and on_tbl and cols_str then
                local tname = strip_schema_prefix(on_tbl)
                if tname and by_name[tname] then
                  local cols = split_top_level_commas(cols_str)
                  add_unique_index_entry(by_name[tname], unquote_sql(idx_name), cols, is_unique, line_no)
                end
              end
            end
          end
        end
      end
    else
      if line:match("^%s*%);") or line:match("^%s*%)%s+") or line:match("^%s*%)%s*$") then
        local cpos = lline:match("comment%s*=%s*()")
        local tbl_comment = cpos and extract_sql_string(line, cpos) or nil
        if tbl_comment and tbl_comment ~= "" then
          current.comment = tbl_comment
        end
        current = nil
      else
        local trimmed = trim(line):gsub(",$", "")
        local ltrimmed = trimmed:lower()
        if trimmed ~= "" and not trimmed:match("^%-%-") and not trimmed:match("^/%*") then
          if ltrimmed:match("^primary%s+key") then
          local open_p = trimmed:find("%(")
          local cols_str = open_p and extract_balanced_parens(trimmed, open_p) or nil
          if cols_str then
            add_unique_index_entry(current, "PRIMARY", split_top_level_commas(cols_str), true, line_no)
          end
        elseif ltrimmed:match("^unique%s+key")
          or ltrimmed:match("^unique%s+index")
          or ltrimmed:match("^fulltext%s+key")
          or ltrimmed:match("^fulltext%s+index")
          or ltrimmed:match("^spatial%s+key")
          or ltrimmed:match("^spatial%s+index")
          or ltrimmed:match("^key%s+")
          or ltrimmed:match("^index%s+")
        then
          local is_unique = ltrimmed:match("^unique%s+") ~= nil
          local name_pos = ltrimmed:match("^unique%s+key%s+()")
            or ltrimmed:match("^unique%s+index%s+()")
            or ltrimmed:match("^fulltext%s+key%s+()")
            or ltrimmed:match("^fulltext%s+index%s+()")
            or ltrimmed:match("^spatial%s+key%s+()")
            or ltrimmed:match("^spatial%s+index%s+()")
            or ltrimmed:match("^key%s+()")
            or ltrimmed:match("^index%s+()")
          local idx_name, after_name = nil, nil
          if name_pos then
            idx_name, after_name = trimmed:sub(name_pos):match("^([^%s%(]+)(.*)$")
          end
          local open_p = after_name and after_name:find("%(") or nil
          local cols_str = open_p and extract_balanced_parens(after_name, open_p) or nil
          if idx_name and cols_str then
            add_unique_index_entry(current, unquote_sql(idx_name), split_top_level_commas(cols_str), is_unique, line_no)
          end
        elseif ltrimmed:match("^unique%s*%(") then
          local open_p = trimmed:find("%(")
          local cols_str = open_p and extract_balanced_parens(trimmed, open_p) or nil
          if cols_str then
            local cols = split_top_level_commas(cols_str)
            add_unique_index_entry(current, "unique_" .. table.concat(cols, "_"), cols, true, line_no)
          end
        elseif (ltrimmed:match("^constraint%s+") or ltrimmed:match("^foreign%s+key")) and ltrimmed:find("foreign%s+key") then
          local fk_pos = ltrimmed:find("foreign%s+key")
          local open_p = fk_pos and trimmed:find("%(", fk_pos) or nil
          local col_str = open_p and extract_balanced_parens(trimmed, open_p) or nil
          local ref_pos = ltrimmed:match("references%s+()")
          local ref = ref_pos and trimmed:sub(ref_pos):match("^([^%s%(]+)") or nil
          if col_str and ref then
            local cols = split_top_level_commas(col_str)
            current.foreign_keys[#current.foreign_keys + 1] = {
              column = table.concat(cols, ", "),
              to_table = strip_schema_prefix(ref),
              line = line_no,
            }
          end
        elseif ltrimmed:match("^constraint%s+") and ltrimmed:find("primary%s+key") then
          local pk_pos = ltrimmed:find("primary%s+key")
          local open_p = pk_pos and trimmed:find("%(", pk_pos) or nil
          local cols_str = open_p and extract_balanced_parens(trimmed, open_p) or nil
          if cols_str then
            add_unique_index_entry(current, "PRIMARY", split_top_level_commas(cols_str), true, line_no)
          end
        elseif ltrimmed:match("^constraint%s+") and ltrimmed:find("unique%s*%(") then
          local cname_pos = ltrimmed:match("^constraint%s+()")
          local cname = cname_pos and trimmed:sub(cname_pos):match("^([^%s]+)") or nil
          local uq_pos = ltrimmed:find("unique%s*%(")
          local open_p = uq_pos and trimmed:find("%(", uq_pos) or nil
          local cols_str = open_p and extract_balanced_parens(trimmed, open_p) or nil
          if cname and cols_str then
            add_unique_index_entry(current, unquote_sql(cname), split_top_level_commas(cols_str), true, line_no)
          end
        elseif not ltrimmed:match("^constraint%s+") and not ltrimmed:match("^check%s*") and not ltrimmed:match("^foreign%s+key") then
          local col_raw, rest = trimmed:match("^(`[^`]+`)%s+(.+)$")
          if not col_raw then
            col_raw, rest = trimmed:match('^("[^"]+")%s+(.+)$')
          end
          if not col_raw then
            col_raw, rest = trimmed:match("^([%a_][%w_]*)%s+(.+)$")
          end
          if col_raw and rest then
            local lrest = rest:lower()
            local type_end = lrest:match("^character%s+varying%([^%)]+%)()")
              or lrest:match("^character%s+varying()")
              or lrest:match("^timestamp%s+without%s+time%s+zone()")
              or lrest:match("^timestamp%s+with%s+time%s+zone()")
              or lrest:match("^double%s+precision()")
              or lrest:match("^[%w_]+%s*%([^%)]+%)()")
              or lrest:match("^[%w_]+()")
            local col_type = type_end and rest:sub(1, type_end - 1) or nil
            local cpos = lrest:match("comment%s+()")
            local col_comment = cpos and extract_sql_string(rest, cpos) or nil
            local dpos = lrest:match("default%s+()")
            local col_default = nil
            if dpos then
              if rest:sub(dpos, dpos) == "'" then
                col_default = extract_sql_string(rest, dpos)
              else
                col_default = rest:sub(dpos):match("^([^%s,]+)")
              end
            end
            current.columns[#current.columns + 1] = {
              name = unquote_sql(col_raw),
              type = col_type or "unknown",
              nullable = lrest:find("not%s+null") == nil,
              default = col_default,
              comment = col_comment,
            }
          end
        end
        end
      end
    end
  end

  f:close()
  populate_referenced_by(tables, by_name)
  table.sort(tables, function(a, b) return a.name < b.name end)
  return tables, nil
end

local function prefers_sql_schema(rails_root)
  local f = io.open(rails_root .. "/config/application.rb", "r")
  if not f then
    return false
  end
  local content = f:read("*a") or ""
  f:close()
  return content:find("schema_format%s*=%s*:sql") ~= nil
end

---Discover schema files (`db/schema.rb`, `db/structure.sql`, and multi-DB `db/*_schema.rb` / `db/*_structure.sql`).
---Ordered with the primary configured format first.
---@param rails_root string
---@return string[]
function M.list_sources(rails_root)
  local found = {}
  local seen = {}
  local function add(p)
    if not seen[p] and project.file_exists(p) then
      seen[p] = true
      found[#found + 1] = p
    end
  end

  local schema_rb = rails_root .. "/db/schema.rb"
  local structure_sql = rails_root .. "/db/structure.sql"
  if prefers_sql_schema(rails_root) then
    add(structure_sql)
    add(schema_rb)
  else
    add(schema_rb)
    add(structure_sql)
  end

  -- Discover multi-DB schemas (Rails 7/8 primary/queue/cache/cable or custom DBs)
  if rex and rex.exec then
    local files = project.list_files(rails_root, "db", nil)
    for i = 1, #files do
      local rel = files[i]
      if rel:match("^db/[^/]+_schema%.rb$") or rel:match("^db/[^/]+_structure%.sql$") then
        add(rails_root .. "/" .. rel)
      end
    end
  else
    for _, name in ipairs({
      "primary_schema.rb", "primary_structure.sql",
      "queue_schema.rb", "cache_schema.rb", "cable_schema.rb",
    }) do
      add(rails_root .. "/db/" .. name)
    end
  end

  return found
end

---Load and parse a specific schema file with lightweight fingerprint caching.
---@param path string
---@return table[]? tables
---@return string? err
function M.load_file(path)
  local fp = file_fingerprint(path)
  if fp and parse_cache[path] and parse_cache[path].fp == fp then
    return parse_cache[path].tables, nil
  end
  local tables, err
  if path:match("%.sql$") then
    tables, err = M.parse_structure_sql(path)
  else
    tables, err = M.parse_schema_rb(path)
  end
  if tables and fp then
    parse_cache[path] = { fp = fp, tables = tables }
  end
  return tables, err
end

function M.clear_cache()
  parse_cache = {}
end

---Auto-detect and parse `db/schema.rb`, `db/structure.sql`, or a multi-DB schema in `rails_root`.
---@param rails_root string
---@param preferred_path? string
---@return table[]? tables
---@return string? source_path
---@return string? err
function M.load(rails_root, preferred_path)
  if preferred_path and preferred_path ~= "" then
    local tables, err = M.load_file(preferred_path)
    return tables, preferred_path, err
  end
  local sources = M.list_sources(rails_root)
  if #sources == 0 then
    return nil, nil, "Neither db/schema.rb nor db/structure.sql found in " .. rails_root
  end
  local tables, err = M.load_file(sources[1])
  return tables, sources[1], err
end

---Flatten all columns across all tables for cross-table column search.
---@param tables table[]
---@return table[]
function M.search_columns(tables)
  local out = {}
  for i = 1, #tables do
    local t = tables[i]
    for j = 1, #t.columns do
      local c = t.columns[j]
      out[#out + 1] = {
        table_name = t.name,
        table_comment = t.comment,
        table = t,
        column = c,
      }
    end
  end
  return out
end

---Render a compact Markdown summary of a table (ideal for pasting to an AI coding agent).
---@param tbl table
---@param model_info? { enums?: table<string, table>, associations?: table[] }
---@return string
function M.format_markdown(tbl, model_info)
  local lines = {}
  local header = "## Table `" .. tbl.name .. "`"
  if tbl.comment and tbl.comment ~= "" then
    header = header .. " (" .. tbl.comment .. ")"
  end
  lines[#lines + 1] = header
  lines[#lines + 1] = string.format("Source: `%s:%d`", tbl.source or "", tbl.line or 1)
  lines[#lines + 1] = ""
  lines[#lines + 1] = "| Column | Type | Null | Default | Comment |"
  lines[#lines + 1] = "| --- | --- | --- | --- | --- |"
  local enums = model_info and model_info.enums or nil
  for i = 1, #tbl.columns do
    local c = tbl.columns[i]
    local comment = c.comment or ""
    local enum_info = enums and enums[c.name] or nil
    if enum_info and enum_info.summary then
      local enum_txt = "enum: " .. enum_info.summary
      comment = comment ~= "" and (comment .. " (" .. enum_txt .. ")") or enum_txt
    end
    lines[#lines + 1] = string.format(
      "| `%s` | `%s` | %s | %s | %s |",
      escape_md_cell(c.name),
      escape_md_cell(c.type),
      c.nullable and "yes" or "NO",
      c.default and ("`" .. escape_md_cell(c.default) .. "`") or "",
      escape_md_cell(comment)
    )
  end
  if #tbl.indexes > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "### Indexes"
    for i = 1, #tbl.indexes do
      local idx = tbl.indexes[i]
      lines[#lines + 1] = string.format(
        "- `%s` (%s)%s",
        idx.name,
        table.concat(idx.columns, ", "),
        idx.unique and " UNIQUE" or ""
      )
    end
  end
  if #tbl.foreign_keys > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "### Foreign Keys"
    for i = 1, #tbl.foreign_keys do
      local fk = tbl.foreign_keys[i]
      lines[#lines + 1] = string.format(
        "- `%s` -> `%s`",
        fk.column or "?",
        fk.to_table
      )
    end
  end
  if tbl.referenced_by and #tbl.referenced_by > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "### Referenced By"
    for i = 1, #tbl.referenced_by do
      local ref = tbl.referenced_by[i]
      lines[#lines + 1] = string.format(
        "- `%s.%s`",
        ref.from_table,
        ref.column or "?"
      )
    end
  end
  if model_info and model_info.associations and #model_info.associations > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "### Model Associations"
    for i = 1, #model_info.associations do
      local a = model_info.associations[i]
      local suffix = ""
      if a.polymorphic then
        suffix = " (polymorphic)"
      elseif a.through then
        suffix = " (through :" .. a.through .. ")"
      elseif a.class_name then
        suffix = " (class_name: " .. a.class_name .. ")"
      end
      lines[#lines + 1] = string.format("- `%s :%s`%s", a.kind, a.name, suffix)
    end
  end
  return table.concat(lines, "\n")
end

---Render a table plus all directly referenced FK / model association target tables in one Markdown document.
---@param tbl table
---@param by_name table<string, table>
---@param model_info? { enums?: table<string, table>, associations?: table[] }
---@return string
function M.format_markdown_with_relations(tbl, by_name, model_info)
  local sections = { M.format_markdown(tbl, model_info) }
  local seen = { [tbl.name] = true }
  for i = 1, #tbl.foreign_keys do
    local target = by_name[tbl.foreign_keys[i].to_table]
    if target and not seen[target.name] then
      seen[target.name] = true
      sections[#sections + 1] = M.format_markdown(target)
    end
  end
  if model_info and model_info.associations then
    for i = 1, #model_info.associations do
      local a = model_info.associations[i]
      if a.target_tables then
        for j = 1, #a.target_tables do
          local target = by_name[a.target_tables[j]]
          if target and not seen[target.name] then
            seen[target.name] = true
            sections[#sections + 1] = M.format_markdown(target)
            break
          end
        end
      end
    end
  end
  return table.concat(sections, "\n\n---\n\n")
end

return M

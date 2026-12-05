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
  -- Lambda default: `-> { "CURRENT_TIMESTAMP" }`
  if line:sub(pos, pos + 1) == "->" then
    local brace_open = line:find("{", pos + 2, true)
    if brace_open then
      local depth = 0
      local i = brace_open
      local len = #line
      while i <= len do
        local ch = line:sub(i, i)
        if ch == "{" then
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
  local bare = line:sub(pos):match("^([^,%s%)]+)")
  return bare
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

local function file_fingerprint(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local size = f:seek("end") or 0
  f:seek("set", 0)
  local head = f:read(256) or ""
  local tail = ""
  if size > 256 then
    f:seek("set", math.max(0, size - 256))
    tail = f:read(256) or ""
  end
  f:close()
  return tostring(size) .. "\0" .. head .. "\0" .. tail
end

local function add_unique_index_entry(tbl, name, cols, unique, line_no)
  tbl.indexes[#tbl.indexes + 1] = {
    name = name,
    columns = cols,
    unique = unique == true,
    line = line_no,
  }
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
  local line_no = 0

  for line in f:lines() do
    line_no = line_no + 1
    if not current then
      local tname = line:match('^%s*create_table%s+"([^"]+)"')
        or line:match("^%s*create_table%s+'([^']+)'")
      if tname then
        local id_opt = extract_ruby_option(line, "id")
        local pk_opt = extract_ruby_option(line, "primary_key")
        local cols = {}
        if id_opt ~= "false" then
          local id_type = "bigint"
          if id_opt and id_opt ~= "" then
            id_type = id_opt:gsub("^:", "")
          end
          local pk_name = (pk_opt and pk_opt ~= "" and not pk_opt:match("^%[")) and pk_opt or "id"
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
          comment = extract_ruby_option(line, "comment"),
          line = line_no,
          source = path,
          columns = cols,
          indexes = {},
          foreign_keys = {},
          referenced_by = {},
        }
        tables[#tables + 1] = current
        by_name[tname] = current
      else
        -- Standalone `add_foreign_key "from", "to", ...`
        local fk_from, fk_to = line:match('^%s*add_foreign_key%s+["\']([^"\']+)["\'],%s*["\']([^"\']+)["\']')
        if fk_from and fk_to and by_name[fk_from] then
          local fk_col = extract_ruby_option(line, "column")
          if not fk_col or fk_col == "" then
            fk_col = project.singularize(fk_to) .. "_id"
          end
          by_name[fk_from].foreign_keys[#by_name[fk_from].foreign_keys + 1] = {
            to_table = fk_to,
            column = fk_col,
            line = line_no,
          }
        else
          -- Standalone `add_index "table", ["col1", "col2"], ...` or `add_index "table", "col", ...`
          local idx_tbl, idx_cols_bracket = line:match('^%s*add_index%s+["\']([^"\']+)["\'],%s*%[(.-)%]')
          local idx_single_col = nil
          if not idx_tbl then
            idx_tbl, idx_single_col = line:match('^%s*add_index%s+["\']([^"\']+)["\'],%s*["\']([^"\']+)["\']')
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
                extract_ruby_option(line, "name") or ("idx_" .. table.concat(cols, "_")),
                cols,
                line:find("unique:%s*true") ~= nil,
                line_no
              )
            end
          end
        end
      end
    else
      if line:match("^%s*end%s*$") then
        current = nil
      else
        local idx_cols = line:match("^%s*t%.index%s+%[(.-)%]")
        local idx_single = not idx_cols and line:match('^%s*t%.index%s+["\']([^"\']+)["\']') or nil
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
            extract_ruby_option(line, "name") or ("idx_" .. table.concat(cols, "_")),
            cols,
            line:find("unique:%s*true") ~= nil,
            line_no
          )
        else
          local col_type, col_name = line:match('^%s*t%.([%w_]+)%s+"([^"]+)"')
          if not col_type then
            col_type, col_name = line:match("^%s*t%.([%w_]+)%s+'([^']+)'")
          end
          if col_type and col_name and col_type ~= "index" and col_type ~= "check_constraint" then
            current.columns[#current.columns + 1] = {
              name = col_name,
              type = col_type,
              nullable = line:find("null:%s*false") == nil,
              default = extract_ruby_option(line, "default"),
              comment = extract_ruby_option(line, "comment"),
            }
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

local function parse_pg_alter_clause(tname, clause, by_name, line_no)
  local tbl = by_name[tname]
  if not tbl then
    return
  end
  local fk_start = clause:find("FOREIGN%s+KEY")
  if fk_start then
    local open_p = clause:find("%(", fk_start)
    local fk_cols_str = open_p and extract_balanced_parens(clause, open_p) or nil
    local ref = clause:match("REFERENCES%s+([^%s%(]+)")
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

  local pk_start = clause:find("PRIMARY%s+KEY")
  if pk_start then
    local open_p = clause:find("%(", pk_start)
    local pk_cols_str = open_p and extract_balanced_parens(clause, open_p) or nil
    if pk_cols_str then
      local cols = split_top_level_commas(pk_cols_str)
      add_unique_index_entry(tbl, "PRIMARY", cols, true, line_no)
    end
    return
  end

  local uq_name, uq_pos = clause:match("ADD%s+CONSTRAINT%s+([^%s]+)%s+UNIQUE%s*()")
  if uq_name and uq_pos then
    local open_p = clause:find("%(", uq_pos)
    local uq_cols_str = open_p and extract_balanced_parens(clause, open_p) or nil
    if uq_cols_str then
      add_unique_index_entry(tbl, unquote_sql(uq_name), split_top_level_commas(uq_cols_str), true, line_no)
    end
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
    if not current then
      -- Continue multi-line PostgreSQL `ALTER TABLE ...` statement
      if pending_alter_table then
        pending_alter_buf = pending_alter_buf .. " " .. trim(line)
        if line:find(";", 1, true) then
          parse_pg_alter_clause(pending_alter_table, pending_alter_buf, by_name, pending_alter_line)
          pending_alter_table = nil
          pending_alter_buf = nil
          pending_alter_line = nil
        end
      else
        -- Match MySQL: CREATE TABLE `foo` (  or Postgres: CREATE TABLE public.foo ( / CREATE TABLE "public"."foo" (
        local raw_name = line:match("^%s*CREATE%s+TABLE%s+IF%s+NOT%s+EXISTS%s+([^%s%(]+)%s*%(")
          or line:match("^%s*CREATE%s+TABLE%s+([^%s%(]+)%s*%(")
        if raw_name then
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
        elseif line:match("^%s*ALTER%s+TABLE%s+") then
          local alter_target = line:match("^%s*ALTER%s+TABLE%s+ONLY%s+([^%s;]+)")
            or line:match("^%s*ALTER%s+TABLE%s+([^%s;]+)")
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
        elseif line:match("^%s*COMMENT%s+ON%s+TABLE%s+") then
          local raw_tbl, is_pos = line:match("^%s*COMMENT%s+ON%s+TABLE%s+([^%s]+)%s+IS%s+()")
          if raw_tbl and is_pos then
            local tname = strip_schema_prefix(raw_tbl)
            local txt = extract_sql_string(line, is_pos)
            if tname and by_name[tname] and txt and txt ~= "" then
              by_name[tname].comment = txt
            end
          end
        elseif line:match("^%s*COMMENT%s+ON%s+COLUMN%s+") then
          local raw_ref, is_pos = line:match("^%s*COMMENT%s+ON%s+COLUMN%s+([^%s]+)%s+IS%s+()")
          if raw_ref and is_pos then
            local txt = extract_sql_string(line, is_pos)
            local prefix, raw_col = raw_ref:match("^(.+)%.([^%.]+)$")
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
          -- PostgreSQL standalone CREATE [UNIQUE] INDEX [CONCURRENTLY] [IF NOT EXISTS] name ON [ONLY] [public.]table ... (cols);
          local is_unique = false
          local rest = line:match("^%s*CREATE%s+UNIQUE%s+INDEX%s+(.+)$")
          if rest then
            is_unique = true
          else
            rest = line:match("^%s*CREATE%s+INDEX%s+(.+)$")
          end
          if rest then
            rest = rest:gsub("^CONCURRENTLY%s+", "")
            rest = rest:gsub("^IF%s+NOT%s+EXISTS%s+", "")
            local idx_name, after_on = rest:match("^([^%s]+)%s+ON%s+(.+)$")
            if idx_name and after_on then
              after_on = after_on:gsub("^ONLY%s+", "")
              local on_tbl, after_tbl = after_on:match("^([^%s%(]+)(.*)$")
              local open_p = after_tbl and after_tbl:find("%(") or nil
              local cols_str = open_p and extract_balanced_parens(after_tbl, open_p) or nil
              if on_tbl and cols_str then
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
      -- Table closing line: `) ENGINE=InnoDB ... COMMENT='...';` or `);`
      if line:match("^%s*%);") or line:match("^%s*%)%s+") or line:match("^%s*%)%s*$") then
        local cpos = line:match("COMMENT%s*=%s*()")
        local tbl_comment = cpos and extract_sql_string(line, cpos) or nil
        if tbl_comment and tbl_comment ~= "" then
          current.comment = tbl_comment
        end
        current = nil
      else
        local trimmed = trim(line):gsub(",$", "")
        if trimmed == "" or trimmed:match("^%-%-") or trimmed:match("^/%*") then
          -- Skip blank lines and SQL comments
        elseif trimmed:match("^PRIMARY%s+KEY") then
          local open_p = trimmed:find("%(")
          local cols_str = open_p and extract_balanced_parens(trimmed, open_p) or nil
          if cols_str then
            add_unique_index_entry(current, "PRIMARY", split_top_level_commas(cols_str), true, line_no)
          end
        elseif trimmed:match("^UNIQUE%s+KEY")
          or trimmed:match("^UNIQUE%s+INDEX")
          or trimmed:match("^FULLTEXT%s+KEY")
          or trimmed:match("^FULLTEXT%s+INDEX")
          or trimmed:match("^SPATIAL%s+KEY")
          or trimmed:match("^SPATIAL%s+INDEX")
          or trimmed:match("^KEY%s+")
          or trimmed:match("^INDEX%s+")
        then
          local is_unique = trimmed:match("^UNIQUE%s+") ~= nil
          local idx_name, after_name = trimmed:match("[KYEX]+%s+([^%s%(]+)(.*)$")
          local open_p = after_name and after_name:find("%(") or nil
          local cols_str = open_p and extract_balanced_parens(after_name, open_p) or nil
          if idx_name and cols_str then
            add_unique_index_entry(current, unquote_sql(idx_name), split_top_level_commas(cols_str), is_unique, line_no)
          end
        elseif trimmed:match("^UNIQUE%s*%(") then
          local open_p = trimmed:find("%(")
          local cols_str = open_p and extract_balanced_parens(trimmed, open_p) or nil
          if cols_str then
            local cols = split_top_level_commas(cols_str)
            add_unique_index_entry(current, "unique_" .. table.concat(cols, "_"), cols, true, line_no)
          end
        elseif trimmed:match("^CONSTRAINT%s+") and trimmed:match("FOREIGN%s+KEY") then
          local fk_pos = trimmed:find("FOREIGN%s+KEY")
          local open_p = fk_pos and trimmed:find("%(", fk_pos) or nil
          local col_str = open_p and extract_balanced_parens(trimmed, open_p) or nil
          local ref = trimmed:match("REFERENCES%s+([^%s%(]+)")
          if col_str and ref then
            local cols = split_top_level_commas(col_str)
            current.foreign_keys[#current.foreign_keys + 1] = {
              column = table.concat(cols, ", "),
              to_table = strip_schema_prefix(ref),
              line = line_no,
            }
          end
        elseif not trimmed:match("^CONSTRAINT%s+") and not trimmed:match("^CHECK%s*") and not trimmed:match("^FOREIGN%s+KEY") then
          -- Column line: `col_name` type ... [NOT NULL] [DEFAULT ...] [COMMENT '...']
          local col_raw, rest = trimmed:match("^(`[^`]+`)%s+(.+)$")
          if not col_raw then
            col_raw, rest = trimmed:match('^("[^"]+")%s+(.+)$')
          end
          if not col_raw then
            col_raw, rest = trimmed:match("^([%a_][%w_]*)%s+(.+)$")
          end
          if col_raw and rest then
            local col_type = rest:match("^(character%s+varying%([^%)]+%))")
              or rest:match("^(character%s+varying)")
              or rest:match("^(timestamp%s+without%s+time%s+zone)")
              or rest:match("^(timestamp%s+with%s+time%s+zone)")
              or rest:match("^(double%s+precision)")
              or rest:match("^([%w_]+%s*%([^%)]+%))")
              or rest:match("^([%w_]+)")
            local cpos = rest:match("COMMENT%s+()")
            local col_comment = cpos and extract_sql_string(rest, cpos) or nil
            local dpos = rest:match("DEFAULT%s+()")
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
              nullable = rest:find("NOT%s+NULL") == nil,
              default = col_default,
              comment = col_comment,
            }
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
---@return string
function M.format_markdown(tbl)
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
  for i = 1, #tbl.columns do
    local c = tbl.columns[i]
    lines[#lines + 1] = string.format(
      "| `%s` | `%s` | %s | %s | %s |",
      escape_md_cell(c.name),
      escape_md_cell(c.type),
      c.nullable and "yes" or "NO",
      c.default and ("`" .. escape_md_cell(c.default) .. "`") or "",
      escape_md_cell(c.comment)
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
  return table.concat(lines, "\n")
end

---Render a table plus all directly referenced FK target tables in one Markdown document.
---@param tbl table
---@param by_name table<string, table>
---@return string
function M.format_markdown_with_relations(tbl, by_name)
  local sections = { M.format_markdown(tbl) }
  local seen = { [tbl.name] = true }
  for i = 1, #tbl.foreign_keys do
    local target = by_name[tbl.foreign_keys[i].to_table]
    if target and not seen[target.name] then
      seen[target.name] = true
      sections[#sections + 1] = M.format_markdown(target)
    end
  end
  return table.concat(sections, "\n\n---\n\n")
end

return M

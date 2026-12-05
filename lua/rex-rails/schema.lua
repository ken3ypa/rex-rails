local project = require("rex-rails.project")

local M = {}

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

local function extract_ruby_option(line, key)
  local dq = line:match(key .. ':%s*"([^"]*)"')
  if dq then
    return dq
  end
  local sq = line:match(key .. ":%s*'([^']*)'")
  if sq then
    return sq
  end
  local bare = line:match(key .. ":%s*([^,%s]+)")
  return bare
end

---Parse Rails `db/schema.rb` into structured tables, columns, indexes, and foreign keys.
---@param path string
---@return table[] tables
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
        current = {
          name = tname,
          comment = extract_ruby_option(line, "comment"),
          line = line_no,
          source = path,
          columns = {},
          indexes = {},
          foreign_keys = {},
        }
        tables[#tables + 1] = current
        by_name[tname] = current
      else
        local fk_from, fk_to = line:match('^%s*add_foreign_key%s+"([^"]+)",%s*"([^"]+)"')
        if fk_from and fk_to and by_name[fk_from] then
          local fk_col = extract_ruby_option(line, "column")
          by_name[fk_from].foreign_keys[#by_name[fk_from].foreign_keys + 1] = {
            to_table = fk_to,
            column = fk_col,
          }
        end
      end
    else
      if line:match("^%s*end%s*$") then
        current = nil
      else
        local idx_cols = line:match("^%s*t%.index%s+%[(.-)%]")
        if idx_cols then
          local cols = {}
          for c in idx_cols:gmatch('["\']([^"\']+)["\']') do
            cols[#cols + 1] = c
          end
          current.indexes[#current.indexes + 1] = {
            name = extract_ruby_option(line, "name") or ("idx_" .. table.concat(cols, "_")),
            columns = cols,
            unique = line:find("unique:%s*true") ~= nil,
          }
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
  table.sort(tables, function(a, b) return a.name < b.name end)
  return tables, nil
end

---Parse Rails `db/structure.sql` (MySQL backticks and PostgreSQL quoted/unquoted DDL).
---@param path string
---@return table[] tables
---@return string? err
function M.parse_structure_sql(path)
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
      -- Match MySQL: CREATE TABLE `foo` (  or Postgres: CREATE TABLE public.foo ( / CREATE TABLE "public"."foo" (
      local raw_name = line:match("^%s*CREATE%s+TABLE%s+IF%s+NOT%s+EXISTS%s+([^%s%(]+)%s*%(")
        or line:match("^%s*CREATE%s+TABLE%s+([^%s%(]+)%s*%(")
      if raw_name then
        -- Strip optional schema prefix like public.
        local clean = raw_name:match("%.([^%.]+)$") or raw_name
        clean = unquote_sql(clean)
        if clean and clean ~= "" then
          current = {
            name = clean,
            comment = nil,
            line = line_no,
            source = path,
            columns = {},
            indexes = {},
            foreign_keys = {},
          }
          tables[#tables + 1] = current
          by_name[clean] = current
        end
      else
        -- PostgreSQL standalone CREATE [UNIQUE] INDEX name ON [public.]table ... (cols);
        local is_unique = false
        local idx_name, on_tbl, cols_str =
          line:match("^%s*CREATE%s+UNIQUE%s+INDEX%s+([^%s]+)%s+ON%s+([^%s]+)%s+.-%(([^%)]+)%)")
        if idx_name then
          is_unique = true
        else
          idx_name, on_tbl, cols_str =
            line:match("^%s*CREATE%s+INDEX%s+([^%s]+)%s+ON%s+([^%s]+)%s+.-%(([^%)]+)%)")
        end
        if idx_name and on_tbl then
          local tname = unquote_sql(on_tbl:match("%.([^%.]+)$") or on_tbl)
          if by_name[tname] then
            local cols = {}
            for c in cols_str:gmatch("[^,]+") do
              cols[#cols + 1] = unquote_sql(c)
            end
            by_name[tname].indexes[#by_name[tname].indexes + 1] = {
              name = unquote_sql(idx_name),
              columns = cols,
              unique = is_unique,
            }
          end
        end
      end
    else
      -- Table closing line: `) ENGINE=InnoDB ... COMMENT='...';` or `);`
      if line:match("^%s*%);") or line:match("^%s*%)%s+") then
        local tbl_comment = line:match("COMMENT%s*=%s*'([^']*)'")
        if tbl_comment and tbl_comment ~= "" then
          current.comment = tbl_comment
        end
        current = nil
      else
        local trimmed = trim(line):gsub(",$", "")
        if trimmed:match("^PRIMARY%s+KEY") then
          local cols_str = trimmed:match("%(([^%)]+)%)")
          if cols_str then
            local cols = {}
            for c in cols_str:gmatch("[^,]+") do
              cols[#cols + 1] = unquote_sql(c)
            end
            current.indexes[#current.indexes + 1] = {
              name = "PRIMARY",
              columns = cols,
              unique = true,
            }
          end
        elseif trimmed:match("^UNIQUE%s+KEY") or trimmed:match("^KEY%s+") then
          local is_unique = trimmed:match("^UNIQUE%s+KEY") ~= nil
          local idx_name, cols_str = trimmed:match("KEY%s+([^%s%(]+)%s*%(([^%)]+)%)")
          if idx_name and cols_str then
            local cols = {}
            for c in cols_str:gmatch("[^,]+") do
              cols[#cols + 1] = unquote_sql(c)
            end
            current.indexes[#current.indexes + 1] = {
              name = unquote_sql(idx_name),
              columns = cols,
              unique = is_unique,
            }
          end
        elseif trimmed:match("^CONSTRAINT%s+") and trimmed:match("FOREIGN%s+KEY") then
          local col = trimmed:match("FOREIGN%s+KEY%s*%(([^%)]+)%)")
          local ref = trimmed:match("REFERENCES%s+([^%s%(]+)")
          if col and ref then
            current.foreign_keys[#current.foreign_keys + 1] = {
              column = unquote_sql(col),
              to_table = unquote_sql(ref:match("%.([^%.]+)$") or ref),
            }
          end
        elseif not trimmed:match("^CONSTRAINT%s+") and not trimmed:match("^CHECK%s+") and trimmed ~= "" then
          -- Column line: `col_name` type ... [NOT NULL] [DEFAULT ...] [COMMENT '...']
          local col_raw, rest = trimmed:match("^(`[^`]+`)%s+(.+)$")
          if not col_raw then
            col_raw, rest = trimmed:match('^("[^"]+")%s+(.+)$')
          end
          if not col_raw then
            col_raw, rest = trimmed:match("^([%a_][%w_]*)%s+(.+)$")
          end
          if col_raw and rest then
            local col_type = rest:match("^([%w_]+%s*%([^%)]+%))")
              or rest:match("^(character%s+varying%([^%)]+%))")
              or rest:match("^(timestamp%s+without%s+time%s+zone)")
              or rest:match("^(timestamp%s+with%s+time%s+zone)")
              or rest:match("^(double%s+precision)")
              or rest:match("^([%w_]+)")
            local col_comment = rest:match("COMMENT%s+'([^']*)'")
            local col_default = rest:match("DEFAULT%s+'([^']*)'")
              or rest:match("DEFAULT%s+([^%s,]+)")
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
  table.sort(tables, function(a, b) return a.name < b.name end)
  return tables, nil
end

---Auto-detect and parse `db/schema.rb` or `db/structure.sql` in `rails_root`.
---@param rails_root string
---@return table[]? tables
---@return string? source_path
---@return string? err
function M.load(rails_root)
  local schema_rb = rails_root .. "/db/schema.rb"
  if project.file_exists(schema_rb) then
    local tables, err = M.parse_schema_rb(schema_rb)
    return tables, schema_rb, err
  end
  local structure_sql = rails_root .. "/db/structure.sql"
  if project.file_exists(structure_sql) then
    local tables, err = M.parse_structure_sql(structure_sql)
    return tables, structure_sql, err
  end
  return nil, nil, "Neither db/schema.rb nor db/structure.sql found in " .. rails_root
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
      c.name,
      c.type,
      c.nullable and "yes" or "NO",
      c.default and ("`" .. c.default .. "`") or "",
      c.comment or ""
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
  return table.concat(lines, "\n")
end

return M

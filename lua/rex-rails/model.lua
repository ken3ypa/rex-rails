local project = require("rex-rails.project")

local M = {}

local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function strip_ruby_comment(line)
  local quote = nil
  local i = 1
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
        i = i + 1
      elseif ch == "#" then
        return line:sub(1, i - 1)
      else
        i = i + 1
      end
    end
  end
  return line
end

local function underscore_class_name(cls)
  if type(cls) ~= "string" or cls == "" then
    return nil
  end
  local s = cls:gsub("^::", "")
  s = s:gsub("::", "/")
  s = s:gsub("([%u]+)([%u][%l])", "%1_%2")
  s = s:gsub("([%l%d])([%u])", "%1_%2")
  s = s:lower()
  return s
end

local function class_name_table_candidates(class_name)
  local u = underscore_class_name(class_name)
  if not u or u == "" then
    return {}
  end
  local out = {}
  local seen = {}
  local function add(t)
    if t and t ~= "" and not seen[t] then
      seen[t] = true
      out[#out + 1] = t
    end
  end
  local slash_as_under = u:gsub("/", "_")
  add(project.pluralize(slash_as_under))
  local last = u:match("([^/]+)$")
  if last and last ~= slash_as_under then
    add(project.pluralize(last))
  end
  return out
end

local function extract_option_string(stmt, key)
  local val = stmt:match("[,%s%(]" .. key .. ":%s*['\"]([^'\"]+)['\"]")
    or stmt:match("[,%s%(]" .. key .. ":%s*:([%w_]+)")
    or stmt:match("[,%s%(]:" .. key .. "%s*=>%s*['\"]([^'\"]+)['\"]")
    or stmt:match("[,%s%(]:" .. key .. "%s*=>%s*:([%w_]+)")
  return val
end

local function extract_balanced(s, open_pos, open_ch, close_ch)
  if not open_pos or s:sub(open_pos, open_pos) ~= open_ch then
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
        quote = nil
        i = i + 1
      else
        i = i + 1
      end
    else
      if ch == '"' or ch == "'" then
        quote = ch
      elseif ch == open_ch then
        depth = depth + 1
      elseif ch == close_ch then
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

local function parse_enum_values(body, kind)
  local entries = {}
  if kind == "percent" then
    local idx = 0
    for word in body:gmatch("[^%s]+") do
      entries[#entries + 1] = { key = word, value = tostring(idx) }
      idx = idx + 1
    end
  elseif kind == "array" then
    local idx = 0
    for item in body:gmatch("[^,]+") do
      local t = trim(item)
      local k = t:match("^:([%w_]+)$") or t:match('^"([^"]+)"$') or t:match("^'([^']+)'$")
      if k then
        entries[#entries + 1] = { key = k, value = tostring(idx) }
        idx = idx + 1
      end
    end
  elseif kind == "hash" then
    for item in body:gmatch("[^,]+") do
      local t = trim(item)
      local k, v = t:match("^([%w_]+):%s*(.+)$")
      if not k then
        k, v = t:match('^["\']([^"\']+)["\']%s*=>%s*(.+)$')
      end
      if not k then
        k, v = t:match("^:([%w_]+)%s*=>%s*(.+)$")
      end
      if k and v then
        v = trim(v):gsub('^"(.*)"$', "%1"):gsub("^'(.*)'$", "%1")
        entries[#entries + 1] = { key = k, value = v }
      end
    end
  end
  if #entries == 0 then
    return nil
  end
  local parts = {}
  for i = 1, math.min(#entries, 8) do
    parts[#parts + 1] = entries[i].key .. "(" .. entries[i].value .. ")"
  end
  local summary = table.concat(parts, ", ")
  if #entries > 8 then
    summary = summary .. ", +" .. tostring(#entries - 8)
  end
  return { entries = entries, summary = summary }
end

local function extract_enum_from_value_pos(stmt, pos)
  local rest = stmt:sub(pos)
  local ws_skip = rest:match("^%s*()") or 1
  local p = pos + ws_skip - 1
  local ch = stmt:sub(p, p)

  if ch == "{" then
    local inner = extract_balanced(stmt, p, "{", "}")
    return inner and parse_enum_values(inner, "hash") or nil
  elseif ch == "[" then
    local inner = extract_balanced(stmt, p, "[", "]")
    return inner and parse_enum_values(inner, "array") or nil
  elseif stmt:sub(p, p + 1) == "%i" or stmt:sub(p, p + 1) == "%I" or stmt:sub(p, p + 1) == "%w" or stmt:sub(p, p + 1) == "%W" then
    local open_ch = stmt:sub(p + 2, p + 2)
    local close_map = { ["["] = "]", ["("] = ")", ["{"] = "}", ["<"] = ">" }
    local close_ch = close_map[open_ch]
    if close_ch then
      local inner = extract_balanced(stmt, p + 2, open_ch, close_ch)
      return inner and parse_enum_values(inner, "percent") or nil
    end
  end
  return nil
end

local function parse_enum_stmt(stmt, line_no, enums)
  local col, after_col = stmt:match("^%s*enum%s*%(?%s*:([%w_]+)%s*,%s*()")
  if not col then
    col, after_col = stmt:match('^%s*enum%s*%(?%s*["\']([%w_]+)["\']%s*,%s*()')
  end
  if col and after_col then
    local parsed = extract_enum_from_value_pos(stmt, after_col)
    if parsed then
      parsed.line = line_no
      enums[col] = parsed
    end
    return
  end

  local kw_col, kw_pos = stmt:match("^%s*enum%s*%(?%s*([%w_]+):%s*()")
  if kw_col and kw_pos then
    local parsed = extract_enum_from_value_pos(stmt, kw_pos)
    if parsed then
      parsed.line = line_no
      enums[kw_col] = parsed
    end
  end
end

local function parse_association_stmt(stmt, line_no, associations)
  local kind, name = stmt:match("^%s*(belongs_to)%s+:([%w_]+)")
  if not kind then
    kind, name = stmt:match("^%s*(has_many)%s+:([%w_]+)")
  end
  if not kind then
    kind, name = stmt:match("^%s*(has_one)%s+:([%w_]+)")
  end
  if not kind then
    kind, name = stmt:match("^%s*(has_and_belongs_to_many)%s+:([%w_]+)")
  end
  if not kind or not name then
    return
  end

  local polymorphic = stmt:find("polymorphic:%s*true") ~= nil or stmt:find(":polymorphic%s*=>%s*true") ~= nil
  local class_name = extract_option_string(stmt, "class_name")
  local foreign_key = extract_option_string(stmt, "foreign_key")
  local through = extract_option_string(stmt, "through")

  local targets = {}
  if not polymorphic then
    if class_name then
      targets = class_name_table_candidates(class_name)
    elseif kind == "belongs_to" or kind == "has_one" then
      targets = { project.pluralize(name) }
    else
      targets = { name }
    end
  end

  associations[#associations + 1] = {
    kind = kind,
    name = name,
    class_name = class_name,
    foreign_key = foreign_key,
    through = through,
    polymorphic = polymorphic,
    target_tables = targets,
    line = line_no,
  }
end

local function count_unclosed(s)
  local balance = 0
  local quote = nil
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
      if ch == '"' or ch == "'" then
        quote = ch
      elseif ch == "{" or ch == "[" or ch == "(" then
        balance = balance + 1
      elseif ch == "}" or ch == "]" or ch == ")" then
        balance = balance - 1
      end
      i = i + 1
    end
  end
  return balance
end

local function needs_continuation(buf)
  local t = buf:gsub("%s+$", "")
  if t:sub(-1) == "," or t:sub(-1) == "\\" then
    return true
  end
  return count_unclosed(t) > 0
end

---Statically parse a Rails model file for `table_name`, `enum` definitions, and ActiveRecord associations.
---@param path string
---@return { path: string, table_name?: string, enums: table<string, table>, associations: table[] }?
---@return string? err
function M.parse_file(path)
  local f, err = io.open(path, "r")
  if not f then
    return nil, err
  end

  local table_name = nil
  local enums = {}
  local associations = {}
  local pending = nil
  local pending_line = nil
  local line_no = 0

  local function flush(stmt, start_line)
    local tn = stmt:match('^%s*self%.table_name%s*=%s*["\']([^"\']+)["\']')
    if tn then
      table_name = tn
      return
    end
    if stmt:match("^%s*enum[%s%(]") then
      parse_enum_stmt(stmt, start_line, enums)
      return
    end
    if stmt:match("^%s*belongs_to%s+")
      or stmt:match("^%s*has_many%s+")
      or stmt:match("^%s*has_one%s+")
      or stmt:match("^%s*has_and_belongs_to_many%s+")
    then
      parse_association_stmt(stmt, start_line, associations)
    end
  end

  for raw_line in f:lines() do
    line_no = line_no + 1
    local line = strip_ruby_comment(raw_line)
    if pending then
      pending = pending .. " " .. trim(line)
      if not needs_continuation(pending) then
        flush(pending, pending_line)
        pending = nil
        pending_line = nil
      end
    elseif line:match("^%s*enum[%s%(]")
      or line:match("^%s*belongs_to%s+")
      or line:match("^%s*has_many%s+")
      or line:match("^%s*has_one%s+")
      or line:match("^%s*has_and_belongs_to_many%s+")
      or line:match("^%s*self%.table_name%s*=")
    then
      if needs_continuation(line) then
        pending = line
        pending_line = line_no
      else
        flush(line, line_no)
      end
    end
  end

  if pending then
    flush(pending, pending_line)
  end

  f:close()
  return {
    path = path,
    table_name = table_name,
    enums = enums,
    associations = associations,
  }, nil
end

---On-demand inspect model file(s) corresponding to `table_name` for enums and associations.
---@param rails_root string
---@param table_name string
---@return { files: string[], enums: table<string, table>, associations: table[] }
function M.inspect_for_table(rails_root, table_name)
  local files = project.model_candidates(rails_root, table_name)
  local enums = {}
  local associations = {}
  local seen_assoc = {}

  for i = 1, #files do
    local parsed = M.parse_file(files[i])
    if parsed then
      for col, info in pairs(parsed.enums) do
        if not enums[col] then
          enums[col] = info
        end
      end
      for j = 1, #parsed.associations do
        local a = parsed.associations[j]
        local key = a.kind .. ":" .. a.name
        if not seen_assoc[key] then
          seen_assoc[key] = true
          a.source_file = files[i]
          associations[#associations + 1] = a
        end
      end
    end
  end

  return {
    files = files,
    enums = enums,
    associations = associations,
  }
end

return M

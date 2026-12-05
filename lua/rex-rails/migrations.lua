local project = require("rex-rails.project")
local schema = require("rex-rails.schema")

local M = {}

---Read applied migration versions from `db/schema.rb` or `db/structure.sql` without booting Rails.
---@param rails_root string
---@return { mode: "max"|"set"|"unknown", max_version?: string, versions?: table<string, boolean>, source?: string }
function M.read_applied_versions(rails_root)
  local sources = schema.list_sources(rails_root)
  if #sources == 0 then
    return { mode = "unknown" }
  end
  local src = sources[1]
  local f = io.open(src, "r")
  if not f then
    return { mode = "unknown" }
  end

  if src:match("%.rb$") then
    -- ActiveRecord::Schema[7.1].define(version: 2026_01_01_123456) do
    for line in f:lines() do
      local raw_ver = line:match("version:%s*([%d_]+)")
      if raw_ver then
        f:close()
        return {
          mode = "max",
          max_version = raw_ver:gsub("_", ""),
          source = src,
        }
      end
    end
    f:close()
    return { mode = "unknown", source = src }
  end

  -- structure.sql: parse schema_migrations INSERT / COPY entries
  local versions = {}
  local found_any = false
  local in_insert = false
  local in_copy = false

  for line in f:lines() do
    if in_copy then
      if line:match("^\\.") then
        in_copy = false
      else
        local ver = line:match("^%s*(%d+)%s*$")
        if ver then
          versions[ver] = true
          found_any = true
        end
      end
    elseif in_insert then
      for ver in line:gmatch("'(20%d+)'") do
        versions[ver] = true
        found_any = true
      end
      for ver in line:gmatch("'(19%d+)'") do
        versions[ver] = true
        found_any = true
      end
      if line:find(";", 1, true) then
        in_insert = false
      end
    else
      if line:find("schema_migrations", 1, true) then
        if line:match("^%s*COPY%s+") then
          in_copy = true
        elseif line:match("^%s*INSERT%s+INTO%s+") then
          for ver in line:gmatch("'(%d+)'") do
            versions[ver] = true
            found_any = true
          end
          if not line:find(";", 1, true) then
            in_insert = true
          end
        end
      end
    end
  end

  f:close()
  if not found_any then
    return { mode = "unknown", source = src }
  end
  return { mode = "set", versions = versions, source = src }
end

local function is_pending(version, applied)
  if not applied or applied.mode == "unknown" then
    return false
  end
  if applied.mode == "set" then
    return not applied.versions[version]
  end
  if applied.mode == "max" and applied.max_version then
    return version > applied.max_version
  end
  return false
end

local function list_migration_files(rails_root)
  if rex and rex.exec then
    return project.list_files(rails_root, "db/migrate", ".rb")
  end
  if not rex and io and io.popen then
    -- Standalone Lua fallback (unit tests outside Rex)
    local p = io.popen('ls -1 "' .. rails_root .. '/db/migrate" 2>/dev/null')
    if not p then
      return {}
    end
    local out = {}
    for line in p:lines() do
      if line:match("%.rb$") then
        out[#out + 1] = "db/migrate/" .. line
      end
    end
    p:close()
    return out
  end
  return {}
end

---List migrations under `db/migrate/` sorted newest-first with zero-boot pending detection.
---@param rails_root string
---@return table[]
function M.list(rails_root)
  local files = list_migration_files(rails_root)
  local applied = M.read_applied_versions(rails_root)
  local out = {}

  for i = 1, #files do
    local rel = files[i]
    local base = rel:match("([^/]+)$") or rel
    local version, name = base:match("^(%d+)_(.+)%.rb$")
    if version and name then
      out[#out + 1] = {
        version = version,
        name = name,
        rel_path = rel,
        abs_path = rails_root .. "/" .. rel,
        pending = is_pending(version, applied),
      }
    end
  end

  table.sort(out, function(a, b)
    if a.version ~= b.version then
      return a.version > b.version
    end
    return a.name < b.name
  end)
  return out
end

---Find migrations under `db/migrate/` that reference `table_name` (newest-first, with first matching line).
---@param rails_root string
---@param table_name string
---@return table[]
function M.find_for_table(rails_root, table_name)
  if type(table_name) ~= "string" or table_name == "" then
    return {}
  end
  local all = M.list(rails_root)
  local hits = {}
  local escaped = table_name:gsub("([^%w])", "%%%1")
  local patterns = {
    ":" .. escaped .. "([^%w_])",
    ":" .. escaped .. "$",
    '"' .. escaped .. '"',
    "'" .. escaped .. "'",
    "`" .. escaped .. "`",
  }

  for i = 1, #all do
    local mig = all[i]
    local f = io.open(mig.abs_path, "r")
    if f then
      local line_no = 0
      local matched_line = nil
      local matched_text = nil
      for line in f:lines() do
        line_no = line_no + 1
        if line:find(table_name, 1, true) then
          for p = 1, #patterns do
            if line:match(patterns[p]) then
              matched_line = line_no
              matched_text = line:gsub("^%s+", ""):gsub("%s+$", "")
              break
            end
          end
          if matched_line then
            break
          end
        end
      end
      f:close()
      if matched_line then
        hits[#hits + 1] = {
          version = mig.version,
          name = mig.name,
          rel_path = mig.rel_path,
          abs_path = mig.abs_path,
          pending = mig.pending,
          line = matched_line,
          snippet = matched_text,
        }
      end
    end
  end

  return hits
end

return M

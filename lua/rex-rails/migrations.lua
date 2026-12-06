local project = require("rex-rails.project")
local rspec = require("rex-rails.rspec")
local runner = require("rex-rails.runner")
local schema = require("rex-rails.schema")

local M = {}

local function is_callable(v)
  if type(v) == "function" then
    return true
  end
  if type(v) == "table" then
    local mt = getmetatable(v)
    return mt ~= nil and mt.__call ~= nil
  end
  return false
end

---Read applied migration versions from `db/schema.rb` or `db/structure.sql` without booting Rails.
---@param rails_root string
---@return { mode: "max"|"set"|"unknown", approximate?: boolean, max_version?: string, versions?: table<string, boolean>, source?: string }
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
    for line in f:lines() do
      local raw_ver = line:match("version:%s*([%d_]+)")
      if raw_ver then
        f:close()
        return {
          mode = "max",
          approximate = true,
          max_version = raw_ver:gsub("_", ""),
          source = src,
        }
      end
    end
    f:close()
    return { mode = "unknown", source = src }
  end

  local versions = {}
  local found_any = false
  local in_insert = false
  local in_copy = false

  for line in f:lines() do
    local lline = line:lower()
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
      for ver in line:gmatch("'(%d+)'") do
        versions[ver] = true
        found_any = true
      end
      if line:find(";", 1, true) then
        in_insert = false
      end
    else
      if lline:find("schema_migrations", 1, true) then
        if lline:match("^%s*copy%s+") then
          in_copy = true
        elseif lline:match("^%s*insert%s+into%s+") then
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
  return { mode = "set", approximate = false, versions = versions, source = src }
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
  if rex and is_callable(rex.exec) then
    return project.list_files(rails_root, "db/migrate", ".rb")
  end
  if not rex and io and io.popen then
    local p = io.popen("ls -1 " .. runner.shell_quote(rails_root .. "/db/migrate") .. " 2>/dev/null")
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
---@return table[] migrations
---@return table applied_info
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
  return out, applied
end

local function table_patterns(table_name)
  local escaped = table_name:gsub("([^%w])", "%%%1")
  return {
    ":" .. escaped .. "([^%w_])",
    ":" .. escaped .. "$",
    '"' .. escaped .. '"',
    "'" .. escaped .. "'",
    "`" .. escaped .. "`",
  }
end

local function line_matches_table(line, table_name, patterns)
  if not line:find(table_name, 1, true) then
    return false
  end
  for p = 1, #patterns do
    if line:match(patterns[p]) then
      return true
    end
  end
  return false
end

local function grep_candidate_files(rails_root, table_name)
  if not (rex and is_callable(rex.exec)) then
    return nil
  end
  local res = rex.exec({ "grep", "-rFl", "--", table_name, "db/migrate" }, {
    cwd = rails_root,
    stderr = false,
    timeout = 5,
  })
  if not res then
    return nil
  end
  if not res.ok then
    if res.code == 1 then
      return {}
    end
    return nil
  end
  local set = {}
  for line in (res.stdout or ""):gmatch("[^\r\n]+") do
    local rel = line:gsub("^%./", "")
    if rel ~= "" then
      set[rel] = true
    end
  end
  return set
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
  local candidate_set = grep_candidate_files(rails_root, table_name)
  local hits = {}
  local patterns = table_patterns(table_name)

  for i = 1, #all do
    local mig = all[i]
    if not candidate_set or candidate_set[mig.rel_path] then
      local f = io.open(mig.abs_path, "r")
      if f then
        local line_no = 0
        local matched_line = nil
        local matched_text = nil
        for line in f:lines() do
          line_no = line_no + 1
          if line_matches_table(line, table_name, patterns) then
            matched_line = line_no
            matched_text = line:gsub("^%s+", ""):gsub("%s+$", "")
            break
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
  end

  return hits
end

local function git_prefix(rails_root)
  local res = rex.exec({ "git", "rev-parse", "--show-prefix" }, {
    cwd = rails_root,
    stderr = false,
    timeout = 3,
  })
  if not res or not res.ok or type(res.stdout) ~= "string" then
    return ""
  end
  return res.stdout:gsub("[\r\n]+$", "")
end

local function strip_git_prefix(path, prefix)
  if not prefix or prefix == "" then
    return path
  end
  local plen = #prefix
  if path:sub(1, plen) == prefix then
    return path:sub(plen + 1)
  end
  return nil
end

---Detect migrations added on the current branch (`<base>...HEAD`) or untracked/staged in `db/migrate/`, newest-first.
---@param rails_root string
---@param base_ref? string
---@return table[] branch_migrations
---@return string? resolved_base
function M.find_branch_migrations(rails_root, base_ref)
  if not (rex and is_callable(rex.exec)) then
    return {}, nil
  end
  local base = base_ref or rspec.detect_base_ref(rails_root)
  if not base then
    return {}, nil
  end

  local prefix = git_prefix(rails_root)
  local added_rel = {}

  local diff_res = rex.exec(
    { "git", "-c", "core.quotepath=false", "diff", "--name-only", "--diff-filter=A", base .. "...HEAD", "--", "db/migrate" },
    { cwd = rails_root, stderr = false, timeout = 5 }
  )
  if diff_res and diff_res.ok and type(diff_res.stdout) == "string" then
    for line in diff_res.stdout:gmatch("[^\r\n]+") do
      local rel = strip_git_prefix(line:gsub('^"', ""):gsub('"$', ""), prefix)
      if rel and rel:match("^db/migrate/%d+_.+%.rb$") then
        added_rel[rel] = true
      end
    end
  end

  local st_res = rex.exec(
    { "git", "-c", "core.quotepath=false", "status", "--porcelain", "-uall", "--", "db/migrate" },
    { cwd = rails_root, stderr = false, timeout = 5 }
  )
  if st_res and st_res.ok and type(st_res.stdout) == "string" then
    for line in st_res.stdout:gmatch("[^\r\n]+") do
      local status = line:sub(1, 2)
      if status == "??" or status:find("A", 1, true) then
        local raw = line:sub(4):gsub('^"', ""):gsub('"$', "")
        local rel = strip_git_prefix(raw, prefix)
        if rel and rel:match("^db/migrate/%d+_.+%.rb$") then
          added_rel[rel] = true
        end
      end
    end
  end

  local out = {}
  for rel in pairs(added_rel) do
    local base_name = rel:match("([^/]+)$") or rel
    local version, name = base_name:match("^(%d+)_(.+)%.rb$")
    if version and name and project.file_exists(rails_root .. "/" .. rel) then
      out[#out + 1] = {
        version = version,
        name = name,
        rel_path = rel,
        abs_path = rails_root .. "/" .. rel,
      }
    end
  end

  table.sort(out, function(a, b)
    if a.version ~= b.version then
      return a.version > b.version
    end
    return a.name < b.name
  end)
  return out, base
end

---Build a chained `db:migrate:down` command for rolling back branch migrations newest-first.
---@param rails_bin string
---@param branch_migrations table[]
---@return string?
function M.build_rollback_command(rails_bin, branch_migrations)
  if type(branch_migrations) ~= "table" or #branch_migrations == 0 then
    return nil
  end
  local parts = {}
  for i = 1, #branch_migrations do
    local ver = branch_migrations[i].version
    if ver and ver ~= "" then
      parts[#parts + 1] = rails_bin .. " db:migrate:down VERSION=" .. ver
    end
  end
  if #parts == 0 then
    return nil
  end
  return table.concat(parts, " && ")
end

return M

local M = {}

---Parse `Gemfile.lock` and return a sorted list of `{ name, version }` entries.
---@param rails_root string
---@return table[]? gems
---@return string? err
function M.parse_gemfile_lock(rails_root)
  local path = rails_root .. "/Gemfile.lock"
  local f, err = io.open(path, "r")
  if not f then
    return nil, "Could not open Gemfile.lock: " .. tostring(err)
  end

  local gems = {}
  local seen = {}
  local in_specs = false

  for line in f:lines() do
    if line:match("^%s*specs:%s*$") then
      in_specs = true
    elseif line:match("^%S") then
      in_specs = false
    elseif in_specs then
      -- Exactly 4 leading spaces marks a locked gem entry (6 spaces are its dependencies)
      local name, version = line:match("^    ([%w_%-%.]+)%s+%(([^%)]+)%)%s*$")
      if name and version and not seen[name] then
        seen[name] = true
        gems[#gems + 1] = { name = name, version = version }
      end
    end
  end

  f:close()
  table.sort(gems, function(a, b) return a.name < b.name end)
  return gems, nil
end

local function shell_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

---Resolve the installed filesystem path of a gem via `bundle info --path` in the project's login shell.
---@param rails_root string
---@param gem_name string
---@param opts? { shell?: string }
---@return string? path
---@return string? err
function M.resolve_gem_path(rails_root, gem_name, opts)
  local shell = (opts and opts.shell) or os.getenv("SHELL") or "/bin/zsh"
  local cmd = "bundle info --path " .. shell_quote(gem_name)
  local res, err = rex.exec({ shell, "-lc", cmd }, {
    cwd = rails_root,
    timeout = 15,
  })
  if not res then
    return nil, "Failed to invoke bundle: " .. tostring(err)
  end
  if not res.ok then
    local detail = (res.stderr ~= "" and res.stderr or res.stdout):gsub("^%s+", ""):gsub("%s+$", "")
    return nil, "bundle info failed: " .. detail
  end
  local path = res.stdout:gsub("^%s+", ""):gsub("%s+$", "")
  -- Take last non-empty line in case shell startup printed anything
  local last = nil
  for line in path:gmatch("[^\r\n]+") do
    last = line
  end
  if not last or last == "" then
    return nil, "bundle info returned empty path"
  end
  return last, nil
end

return M

local project = require("rex-rails.project")
local runner = require("rex-rails.runner")

local M = {}

local gem_path_cache = {}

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

---Resolve the installed filesystem path of a gem via `bundle info --path` in the project's login shell.
---Caches results in-memory per `(rails_root, gem_name)` for the session.
---@param rails_root string
---@param gem_name string
---@param opts? { shell?: string, shell_args?: string[], no_cache?: boolean }
---@return string? path
---@return string? err
function M.resolve_gem_path(rails_root, gem_name, opts)
  local cache_key = rails_root .. "\0" .. gem_name
  if not (opts and opts.no_cache) and gem_path_cache[cache_key] then
    return gem_path_cache[cache_key], nil
  end

  local shell = (opts and opts.shell) or os.getenv("SHELL") or "/bin/zsh"
  local bundle_bin
  if opts and type(opts.bundle_cmd) == "string" and opts.bundle_cmd ~= "" then
    bundle_bin = opts.bundle_cmd
  else
    bundle_bin = project.file_exists(rails_root .. "/bin/bundle") and "bin/bundle" or "bundle"
  end
  local cmd = bundle_bin .. " info --path " .. runner.shell_quote(gem_name)
  local res, err = rex.exec(runner.build_shell_argv(shell, cmd, opts), {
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
  gem_path_cache[cache_key] = last
  return last, nil
end

function M.clear_cache()
  gem_path_cache = {}
end

return M

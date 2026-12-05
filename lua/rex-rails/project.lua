local M = {}

local TERMINAL = "com.superlogical.terminal"

function M.file_exists(path)
  local f = io.open(path, "r")
  if f then
    f:close()
    return true
  end
  return false
end

function M.normalize_pwd(raw)
  if type(raw) ~= "string" or raw == "" then
    return nil
  end
  local path = raw:match("^file://[^/]*(/.*)$")
  if path then
    path = path:gsub("%%(%x%x)", function(hex)
      return string.char(tonumber(hex, 16))
    end)
    return path
  end
  return raw
end

---Walk up from `start_dir` to locate the enclosing Rails root (Gemfile + config/application.rb).
---@param start_dir string
---@return string? root
function M.find_rails_root(start_dir)
  if type(start_dir) ~= "string" or start_dir == "" then
    return nil
  end
  local dir = start_dir:gsub("/+$", "")
  if dir == "" then
    dir = "/"
  end
  for _ = 1, 20 do
    if M.file_exists(dir .. "/Gemfile") and M.file_exists(dir .. "/config/application.rb") then
      return dir
    end
    local parent = dir:match("^(.+)/[^/]+$")
    if not parent or parent == dir then
      break
    end
    dir = parent
  end
  return nil
end

---Resolve the current pane's working directory and enclosing Rails project root.
---@param block_id? string
---@return string? rails_root
---@return string? cwd
---@return string? err
function M.current_rails_root(block_id)
  local args = block_id and { block_id = block_id } or {}
  local res, err = rex.block.call(TERMINAL, "pwd", args)
  if err or not res then
    return nil, nil, "Could not read pane working directory: " .. tostring(err)
  end
  local raw = type(res) == "table" and (res.pwd or res.path) or res
  local cwd = M.normalize_pwd(raw)
  if not cwd then
    return nil, nil, "Pane has no reported working directory."
  end
  local root = M.find_rails_root(cwd)
  if not root then
    return nil, cwd, "Not inside a Rails project (no Gemfile + config/application.rb above " .. cwd .. ")."
  end
  return root, cwd, nil
end

---Naive English singularizer for Rails table -> model filename lookup.
---@param table_name string
---@return string[] candidates
function M.model_candidates(root, table_name)
  local singulars = {}
  local function add(s)
    if s and s ~= "" then
      singulars[#singulars + 1] = s
    end
  end

  if table_name:match("ies$") then
    add((table_name:gsub("ies$", "y")))
  elseif table_name:match("statuses$") or table_name:match("addresses$") or table_name:match("classes$") or table_name:match("boxes$") or table_name:match("matches$") then
    add((table_name:gsub("es$", "")))
  elseif table_name:match("ses$") then
    add((table_name:gsub("es$", "")))
    add((table_name:gsub("s$", "")))
  elseif table_name:match("s$") then
    add((table_name:gsub("s$", "")))
  else
    add(table_name)
  end

  local found = {}
  local seen = {}
  for i = 1, #singulars do
    local s = singulars[i]
    local direct = root .. "/app/models/" .. s .. ".rb"
    if not seen[direct] and M.file_exists(direct) then
      seen[direct] = true
      found[#found + 1] = direct
    end
    -- Try namespaced path: foo_bars -> foo/bar.rb
    local ns = s:gsub("_", "/", 1)
    if ns ~= s then
      local nested = root .. "/app/models/" .. ns .. ".rb"
      if not seen[nested] and M.file_exists(nested) then
        seen[nested] = true
        found[#found + 1] = nested
      end
    end
  end
  return found
end

return M

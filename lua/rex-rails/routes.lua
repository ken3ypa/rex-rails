local project = require("rex-rails.project")
local runner = require("rex-rails.runner")

local M = {}

local routes_cache = {}

local HTTP_VERBS = {
  GET = true,
  POST = true,
  PUT = true,
  PATCH = true,
  DELETE = true,
  HEAD = true,
  OPTIONS = true,
  MATCH = true,
  TRACE = true,
}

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

local function is_verb_token(tok)
  if type(tok) ~= "string" or tok == "" then
    return false
  end
  if HTTP_VERBS[tok] then
    return true
  end
  if tok:find("|", 1, true) then
    for part in tok:gmatch("[^|]+") do
      if not HTTP_VERBS[part] then
        return false
      end
    end
    return true
  end
  return false
end

---Compute a content fingerprint across `config/routes.rb` and `config/routes/**/*.rb`.
---@param rails_root string
---@return string
function M.routes_fingerprint(rails_root)
  local files = {}
  local main_routes = rails_root .. "/config/routes.rb"
  if project.file_exists(main_routes) then
    files[#files + 1] = main_routes
  end
  if rex and is_callable(rex.exec) and project.file_exists(rails_root .. "/config/routes") then
    local extra = project.list_files(rails_root, "config/routes", ".rb")
    for i = 1, #extra do
      files[#files + 1] = rails_root .. "/" .. extra[i]
    end
  end
  table.sort(files)
  local parts = {}
  for i = 1, #files do
    local f = io.open(files[i], "r")
    if f then
      local content = f:read("*a") or ""
      f:close()
      parts[#parts + 1] = files[i] .. ":" .. tostring(#content) .. ":" .. content
    end
  end
  return table.concat(parts, "\0")
end

---Parse `rails routes` tabular output into structured route entries.
---@param stdout string
---@return table[]
function M.parse_routes_output(stdout)
  if type(stdout) ~= "string" or stdout == "" then
    return {}
  end
  local out = {}
  for raw_line in stdout:gmatch("[^\r\n]+") do
    local line = raw_line:gsub("\27%[[0-9;?]*[A-Za-z]", "")
    local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
    if trimmed ~= ""
      and not trimmed:match("^Prefix%s+Verb%s+URI")
      and not trimmed:match("^Routes%s+for%s+")
      and not trimmed:match("^%-%-+")
    then
      local tokens = {}
      for tok in trimmed:gmatch("%S+") do
        tokens[#tokens + 1] = tok
      end
      local prefix, verb, uri, target = "", "", nil, nil
      local target_idx = nil

      if #tokens >= 3 and is_verb_token(tokens[1]) and tokens[2]:sub(1, 1) == "/" then
        verb = tokens[1]
        uri = tokens[2]
        target = tokens[3]
        target_idx = 3
      elseif #tokens >= 4 and is_verb_token(tokens[2]) and tokens[3]:sub(1, 1) == "/" then
        prefix = tokens[1]
        verb = tokens[2]
        uri = tokens[3]
        target = tokens[4]
        target_idx = 4
      elseif #tokens >= 3 and tokens[2]:sub(1, 1) == "/" then
        prefix = tokens[1]
        uri = tokens[2]
        target = tokens[3]
        target_idx = 3
      elseif #tokens >= 2 and tokens[1]:sub(1, 1) == "/" then
        uri = tokens[1]
        target = tokens[2]
        target_idx = 2
      end

      if uri and target then
        local constraints = nil
        if target_idx and #tokens > target_idx then
          local rest = {}
          for i = target_idx + 1, #tokens do
            rest[#rest + 1] = tokens[i]
          end
          constraints = table.concat(rest, " ")
        end
        local ctrl, act = target:match("^([%w_/%-]+)#([%w_]+)$")
        out[#out + 1] = {
          prefix = prefix,
          verb = verb,
          uri = uri,
          target = target,
          controller = ctrl,
          action = act,
          constraints = constraints,
        }
      end
    end
  end
  return out
end

---Load routes for `rails_root`, caching parsed output until `config/routes*` changes.
---@param rails_root string
---@param opts? { rails_cmd?: string, shell?: string, shell_args?: string[], no_cache?: boolean }
---@return table[]? routes
---@return boolean cached
---@return string? err
function M.load(rails_root, opts)
  local fp = M.routes_fingerprint(rails_root)
  local entry = routes_cache[rails_root]
  if not (opts and opts.no_cache) and entry and entry.fp == fp then
    return entry.routes, true, nil
  end

  local rails_bin
  if opts and type(opts.rails_cmd) == "string" and opts.rails_cmd ~= "" then
    rails_bin = opts.rails_cmd
  else
    rails_bin = project.file_exists(rails_root .. "/bin/rails") and "bin/rails" or "bundle exec rails"
  end

  local shell = (opts and opts.shell) or os.getenv("SHELL") or "/bin/zsh"
  local res, err = rex.exec(runner.build_shell_argv(shell, rails_bin .. " routes", opts), {
    cwd = rails_root,
    timeout = 30,
  })
  if not res then
    return nil, false, "Failed to invoke rails routes: " .. tostring(err)
  end
  if not res.ok then
    local detail = (res.stderr ~= "" and res.stderr or res.stdout):gsub("^%s+", ""):gsub("%s+$", "")
    return nil, false, "rails routes failed: " .. detail
  end

  local parsed = M.parse_routes_output(res.stdout)
  routes_cache[rails_root] = { fp = fp, routes = parsed }
  return parsed, false, nil
end

function M.clear_cache(rails_root)
  if rails_root then
    routes_cache[rails_root] = nil
  else
    routes_cache = {}
  end
end

local function find_def_line(abs_path, action)
  if not action or action == "" then
    return 1
  end
  local f = io.open(abs_path, "r")
  if not f then
    return 1
  end
  local escaped = action:gsub("([^%w])", "%%%1")
  local pat1 = "^%s*def%s+" .. escaped .. "%s*$"
  local pat2 = "^%s*def%s+" .. escaped .. "[%s%(;#]"
  local line_no = 0
  local found = 1
  for line in f:lines() do
    line_no = line_no + 1
    if line:match(pat1) or line:match(pat2) then
      found = line_no
      break
    end
  end
  f:close()
  return found
end

---Resolve the controller file and `def <action>` line number for a route's `controller#action`.
---@param rails_root string
---@param controller string
---@param action? string
---@return { abs_path: string, rel_path: string, line: integer }?
function M.find_controller_action(rails_root, controller, action)
  if type(controller) ~= "string" or controller == "" then
    return nil
  end
  local rel = "app/controllers/" .. controller .. "_controller.rb"
  local abs = rails_root .. "/" .. rel
  if project.file_exists(abs) then
    return {
      abs_path = abs,
      rel_path = rel,
      line = find_def_line(abs, action),
    }
  end
  if rex and is_callable(rex.exec) and project.file_exists(rails_root .. "/packs") then
    local pack_ctrls = project.list_files(rails_root, "packs", "_controller.rb")
    local suffix = "/app/controllers/" .. controller .. "_controller.rb"
    local slen = #suffix
    for i = 1, #pack_ctrls do
      local p = pack_ctrls[i]
      if p:sub(-slen) == suffix then
        local p_abs = rails_root .. "/" .. p
        return {
          abs_path = p_abs,
          rel_path = p,
          line = find_def_line(p_abs, action),
        }
      end
    end
  end
  return nil
end

return M

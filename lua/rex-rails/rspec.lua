local project = require("rex-rails.project")
local runner = require("rex-rails.runner")

local M = {}

local last_run_by_root = {}

local function map_controller_specs(prefix, ctrl, out)
  out[#out + 1] = prefix .. "requests/" .. ctrl .. "_spec.rb"
  out[#out + 1] = prefix .. "requests/" .. ctrl .. "_controller_spec.rb"
  out[#out + 1] = prefix .. "system/" .. ctrl .. "_spec.rb"
end

---Map a relative Ruby/view/factory file path to candidate RSpec paths (relative to rails_root).
---@param rel_path string
---@return string[] candidates
function M.spec_candidates_for_file(rel_path)
  local out = {}
  local seen = {}
  local function add(p)
    if p and p ~= "" and not seen[p] then
      seen[p] = true
      out[#out + 1] = p
    end
  end

  if type(rel_path) ~= "string" or rel_path == "" then
    return out
  end

  -- Direct spec file (root or Packwerk pack)
  if rel_path:match("^spec/.+_spec%.rb$") or rel_path:match("^packs/[^/]+/spec/.+_spec%.rb$") then
    add(rel_path)
    return out
  end

  -- FactoryBot factories -> matching model spec
  local factory_sub = rel_path:match("^spec/factories/(.+)%.rb$")
  if factory_sub then
    local dir, base = factory_sub:match("^(.-/)([^/]+)$")
    if not dir then
      dir, base = "", factory_sub
    end
    local singulars = project.singularize_candidates(base)
    for i = 1, #singulars do
      add("spec/models/" .. dir .. singulars[i] .. "_spec.rb")
    end
    add("spec/models/" .. factory_sub .. "_spec.rb")
    return out
  end

  -- Packwerk packs: packs/<pack>/app/<subpath>.rb -> packs/<pack>/spec/<subpath>_spec.rb
  local pack_name, pack_app_sub = rel_path:match("^packs/([^/]+)/app/(.+)%.rb$")
  if pack_name and pack_app_sub then
    local spec_prefix = "packs/" .. pack_name .. "/spec/"
    add(spec_prefix .. pack_app_sub .. "_spec.rb")
    local ctrl = pack_app_sub:match("^controllers/(.+)_controller$")
    if ctrl then
      local extra = {}
      map_controller_specs(spec_prefix, ctrl, extra)
      for i = 1, #extra do
        add(extra[i])
      end
    end
    return out
  end

  -- Views: app/views/<dir>/<file> -> view / request / system specs
  local view_dir, view_rest = rel_path:match("^app/views/(.+)/([^/]+)$")
  if view_dir and view_rest then
    add("spec/views/" .. view_dir .. "/" .. view_rest .. "_spec.rb")
    add("spec/requests/" .. view_dir .. "_spec.rb")
    add("spec/system/" .. view_dir .. "_spec.rb")
    return out
  end

  -- Standard Rails app/
  local app_sub = rel_path:match("^app/(.+)%.rb$")
  if app_sub then
    add("spec/" .. app_sub .. "_spec.rb")
    local ctrl = app_sub:match("^controllers/(.+)_controller$")
    if ctrl then
      local extra = {}
      map_controller_specs("spec/", ctrl, extra)
      for i = 1, #extra do
        add(extra[i])
      end
    end
    return out
  end

  -- lib/
  local lib_sub = rel_path:match("^lib/(.+)%.rb$")
  if lib_sub then
    add("spec/lib/" .. lib_sub .. "_spec.rb")
    add("spec/" .. lib_sub .. "_spec.rb")
    return out
  end

  return out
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
  local prefix = res.stdout:gsub("[\r\n]+$", "")
  return prefix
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

local function parse_porcelain_paths(stdout, prefix)
  local changed = {}
  local seen = {}
  for line in (stdout or ""):gmatch("[^\r\n]+") do
    local status = line:sub(1, 2)
    local path = line:sub(4)
    if status:find("R", 1, true) or status:find("C", 1, true) then
      local renamed = path:match(" -> (.+)$")
      if renamed then
        path = renamed
      end
    end
    path = path:gsub('^"', ""):gsub('"$', "")
    path = strip_git_prefix(path, prefix)
    if path and path ~= "" and not seen[path] then
      seen[path] = true
      changed[#changed + 1] = path
    end
  end
  return changed
end

local function resolve_existing_specs(rails_root, changed)
  local specs = {}
  local seen_spec = {}
  for i = 1, #changed do
    local cands = M.spec_candidates_for_file(changed[i])
    for j = 1, #cands do
      local rel = cands[j]
      if not seen_spec[rel] and project.file_exists(rails_root .. "/" .. rel) then
        seen_spec[rel] = true
        specs[#specs + 1] = rel
      end
    end
  end
  table.sort(specs)
  return specs
end

---Collect changed files from git working tree (unstaged, staged, untracked) and resolve existing related specs.
---@param rails_root string
---@return string[] specs
---@return string[] changed_files
---@return string? err
function M.find_related_specs(rails_root)
  local res, err = rex.exec({ "git", "-c", "core.quotepath=false", "status", "--porcelain", "-uall" }, {
    cwd = rails_root,
    timeout = 5,
  })
  if not res then
    return {}, {}, "git status failed: " .. tostring(err)
  end
  if not res.ok then
    return {}, {}, "git status exited " .. tostring(res.code)
  end

  local prefix = git_prefix(rails_root)
  local changed = parse_porcelain_paths(res.stdout, prefix)
  local specs = resolve_existing_specs(rails_root, changed)
  return specs, changed, nil
end

---Detect the repository's default base branch ref (`origin/main`, `origin/master`, `main`, `master`).
---@param rails_root string
---@return string?
function M.detect_base_ref(rails_root)
  for _, ref in ipairs({ "origin/main", "origin/master", "main", "master" }) do
    local res = rex.exec({ "git", "rev-parse", "--verify", "--quiet", ref }, {
      cwd = rails_root,
      stdout = false,
      stderr = false,
      timeout = 3,
    })
    if res and res.ok then
      return ref
    end
  end
  return nil
end

---Collect changed files from committed branch diff (`<base>...HEAD`) and resolve existing related specs.
---@param rails_root string
---@param base_ref? string
---@return string[] specs
---@return string[] changed_files
---@return string? resolved_base
---@return string? err
function M.find_branch_diff_specs(rails_root, base_ref)
  local base = base_ref or M.detect_base_ref(rails_root)
  if not base then
    return {}, {}, nil, nil
  end
  local res, err = rex.exec({ "git", "-c", "core.quotepath=false", "diff", "--name-only", base .. "...HEAD" }, {
    cwd = rails_root,
    timeout = 5,
  })
  if not res then
    return {}, {}, base, "git diff failed: " .. tostring(err)
  end
  if not res.ok then
    return {}, {}, base, nil
  end

  local prefix = git_prefix(rails_root)
  local changed = {}
  local seen = {}
  for line in (res.stdout or ""):gmatch("[^\r\n]+") do
    local path = line:gsub('^"', ""):gsub('"$', "")
    path = strip_git_prefix(path, prefix)
    if path and path ~= "" and not seen[path] then
      seen[path] = true
      changed[#changed + 1] = path
    end
  end
  local specs = resolve_existing_specs(rails_root, changed)
  return specs, changed, base, nil
end

---Return existing modified/untracked `.rb` files in the working tree (for RuboCop on changed files).
---@param rails_root string
---@return string[] files
---@return string? err
function M.find_changed_ruby_files(rails_root)
  local res, err = rex.exec({ "git", "-c", "core.quotepath=false", "status", "--porcelain", "-uall" }, {
    cwd = rails_root,
    timeout = 5,
  })
  if not res then
    return {}, "git status failed: " .. tostring(err)
  end
  if not res.ok then
    return {}, "git status exited " .. tostring(res.code)
  end
  local prefix = git_prefix(rails_root)
  local changed = parse_porcelain_paths(res.stdout, prefix)
  local rb_files = {}
  for i = 1, #changed do
    local rel = changed[i]
    if rel:match("%.rb$") and project.file_exists(rails_root .. "/" .. rel) then
      rb_files[#rb_files + 1] = rel
    end
  end
  table.sort(rb_files)
  return rb_files, nil
end

---List all RSpec files (`spec/**/*_spec.rb` and Packwerk `packs/**/spec/**/*_spec.rb`).
---@param rails_root string
---@return string[]
function M.list_all_specs(rails_root)
  local out = project.list_files(rails_root, "spec", "_spec.rb")
  if project.file_exists(rails_root .. "/packs") then
    local pack_specs = project.list_files(rails_root, "packs", "_spec.rb")
    for i = 1, #pack_specs do
      out[#out + 1] = pack_specs[i]
    end
    table.sort(out)
  end
  return out
end

function M.set_last_command(rails_root, cmd, label)
  last_run_by_root[rails_root] = { cmd = cmd, label = label }
end

function M.get_last_command(rails_root)
  return last_run_by_root[rails_root]
end

local function detect_status_file_path(rails_root)
  for _, helper in ipairs({ "spec/spec_helper.rb", "spec/rails_helper.rb" }) do
    local f = io.open(rails_root .. "/" .. helper, "r")
    if f then
      local content = f:read("*a") or ""
      f:close()
      local configured = content:match('example_status_persistence_file_path%s*=%s*["\']([^"\']+)["\']')
      if configured and configured ~= "" then
        local clean = configured:gsub("^%./", "")
        local abs = clean:sub(1, 1) == "/" and clean or (rails_root .. "/" .. clean)
        if project.file_exists(abs) then
          return abs
        end
      end
    end
  end
  for _, rel in ipairs({ "spec/examples.txt", ".rspec_status", "tmp/rspec_examples.txt" }) do
    local abs = rails_root .. "/" .. rel
    if project.file_exists(abs) then
      return abs
    end
  end
  return nil
end

---Parse RSpec's `example_status_persistence_file_path` (e.g. `spec/examples.txt`) for failed examples.
---@param rails_root string
---@return table[]
function M.parse_rspec_status(rails_root)
  local status_path = detect_status_file_path(rails_root)
  if not status_path then
    return {}
  end
  local f = io.open(status_path, "r")
  if not f then
    return {}
  end
  local out = {}
  local seen = {}
  for line in f:lines() do
    local raw_id, status, duration = line:match("^%s*([^|%s]+)%s*|%s*([%w_]+)%s*|%s*([^|]-)%s*|")
    if raw_id and status == "failed" then
      local target = raw_id:gsub("^%./", "")
      if not seen[target] then
        seen[target] = true
        local file = target:match("^([^:%[]+)") or target
        local line_no = tonumber(target:match(":(%d+)$"))
        out[#out + 1] = {
          target = target,
          file = file,
          line = line_no,
          duration = duration and duration ~= "" and duration or nil,
          source = "status",
        }
      end
    end
  end
  f:close()
  return out
end

---Extract failed examples from the latest `Failed examples:` section of RSpec terminal output.
---@param text string
---@return table[]
function M.parse_failed_output(text)
  if type(text) ~= "string" or text == "" then
    return {}
  end
  local clean = text:gsub("\27%[[0-9;?]*[A-Za-z]", "")
  local last_section = nil
  local search_from = 1
  while true do
    local s, e = clean:find("Failed examples:", search_from, true)
    if not s then
      break
    end
    last_section = e + 1
    search_from = e + 1
  end
  if not last_section then
    return {}
  end

  local tail = clean:sub(last_section)
  local out = {}
  local seen = {}
  for line in tail:gmatch("[^\r\n]+") do
    local raw_target, desc = line:match("^%s*rspec%s+([^%s]+)%s+#%s*(.+)$")
    if not raw_target then
      raw_target = line:match("^%s*rspec%s+(%.?/[^%s]+:%d+)%s*$")
    end
    if raw_target then
      local target = raw_target:gsub("^%./", "")
      if not seen[target] then
        seen[target] = true
        local file = target:match("^([^:%[]+)") or target
        local line_no = tonumber(target:match(":(%d+)$"))
        out[#out + 1] = {
          target = target,
          file = file,
          line = line_no,
          description = desc and desc:gsub("%s+$", "") or nil,
          source = "pane",
        }
      end
    end
  end
  return out
end

---Collect failed RSpec examples from the current tab's `rspec*` pane output and `.rspec_status` / `spec/examples.txt`.
---@param ctx table
---@param rails_root string
---@return table[]
function M.find_failed_examples(ctx, rails_root)
  local out = {}
  local seen = {}

  local rspec_block = runner.find_block_by_label_prefix(ctx, "rspec")
  if rspec_block then
    local text = runner.capture_block_tail(rspec_block, 262144)
    local from_pane = M.parse_failed_output(text)
    for i = 1, #from_pane do
      local item = from_pane[i]
      if not seen[item.target] then
        seen[item.target] = true
        out[#out + 1] = item
      end
    end
  end

  local from_status = M.parse_rspec_status(rails_root)
  for i = 1, #from_status do
    local item = from_status[i]
    if not seen[item.target] then
      seen[item.target] = true
      out[#out + 1] = item
    end
  end

  return out
end

return M

local project = require("rex-rails.project")

local M = {}

---Map a relative Ruby file path to candidate RSpec paths (relative to rails_root).
---@param rel_path string
---@return string[] candidates
function M.spec_candidates_for_file(rel_path)
  local out = {}
  if type(rel_path) ~= "string" or rel_path == "" then
    return out
  end
  if rel_path:match("^spec/.+_spec%.rb$") then
    out[#out + 1] = rel_path
    return out
  end
  local app_sub = rel_path:match("^app/(.+)%.rb$")
  if app_sub then
    out[#out + 1] = "spec/" .. app_sub .. "_spec.rb"
    -- Rails controllers often map to request specs too
    local ctrl = app_sub:match("^controllers/(.+)_controller$")
    if ctrl then
      out[#out + 1] = "spec/requests/" .. ctrl .. "_spec.rb"
      out[#out + 1] = "spec/requests/" .. ctrl .. "_controller_spec.rb"
    end
    return out
  end
  local lib_sub = rel_path:match("^lib/(.+)%.rb$")
  if lib_sub then
    out[#out + 1] = "spec/lib/" .. lib_sub .. "_spec.rb"
    out[#out + 1] = "spec/" .. lib_sub .. "_spec.rb"
    return out
  end
  return out
end

---Collect changed files from git (unstaged, staged, and untracked) and resolve existing related specs.
---@param rails_root string
---@return string[] specs
---@return string[] changed_files
---@return string? err
function M.find_related_specs(rails_root)
  local res, err = rex.exec({ "git", "status", "--porcelain", "-uall" }, {
    cwd = rails_root,
    timeout = 5,
  })
  if not res then
    return {}, {}, "git status failed: " .. tostring(err)
  end
  if not res.ok then
    return {}, {}, "git status exited " .. tostring(res.code)
  end

  local changed = {}
  local specs = {}
  local seen_spec = {}

  for line in (res.stdout or ""):gmatch("[^\r\n]+") do
    local path = line:sub(4)
    -- Handle rename syntax `old -> new`
    local renamed = path:match(" -> (.+)$")
    if renamed then
      path = renamed
    end
    path = path:gsub('^"', ""):gsub('"$', "")
    if path ~= "" then
      changed[#changed + 1] = path
      local cands = M.spec_candidates_for_file(path)
      for i = 1, #cands do
        local rel = cands[i]
        if not seen_spec[rel] and project.file_exists(rails_root .. "/" .. rel) then
          seen_spec[rel] = true
          specs[#specs + 1] = rel
        end
      end
    end
  end

  table.sort(specs)
  return specs, changed, nil
end

return M

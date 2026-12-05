local project = require("rex-rails.project")
local rspec = require("rex-rails.rspec")

local M = {}

---Extract `{ dir, singular, plural }` stem from a Rails relative file path.
---@param rel_path string
---@return table?
local function extract_stem(rel_path)
  local sub = rel_path:match("^app/models/(.+)%.rb$")
    or rel_path:match("^spec/models/(.+)_spec%.rb$")
  if sub then
    local dir, base = sub:match("^(.-/)([^/]+)$")
    if not dir then
      dir, base = "", sub
    end
    return { dir = dir, singular = base, plural = project.pluralize(base) }
  end

  local ctrl = rel_path:match("^app/controllers/(.+)_controller%.rb$")
    or rel_path:match("^spec/controllers/(.+)_controller_spec%.rb$")
    or rel_path:match("^spec/requests/(.+)_controller_spec%.rb$")
    or rel_path:match("^spec/requests/(.+)_spec%.rb$")
    or rel_path:match("^spec/system/(.+)_spec%.rb$")
  if ctrl then
    local dir, base = ctrl:match("^(.-/)([^/]+)$")
    if not dir then
      dir, base = "", ctrl
    end
    local sing = project.singularize(base)
    return { dir = dir, singular = sing, plural = base }
  end

  local factory = rel_path:match("^spec/factories/(.+)%.rb$")
  if factory then
    local dir, base = factory:match("^(.-/)([^/]+)$")
    if not dir then
      dir, base = "", factory
    end
    local sing = project.singularize(base)
    return { dir = dir, singular = sing, plural = project.pluralize(sing) }
  end

  local view_dir = rel_path:match("^app/views/(.+)/[^/]+$")
  if view_dir then
    local dir, base = view_dir:match("^(.-/)([^/]+)$")
    if not dir then
      dir, base = "", view_dir
    end
    local sing = project.singularize(base)
    return { dir = dir, singular = sing, plural = base }
  end

  return nil
end

---Resolve existing Rails files related to `rel_path` (Model / Controller / Specs / Factory / Serializer / Policy / Views).
---@param rails_root string
---@param rel_path string
---@return table[] related_items
---@return string? table_name
function M.find_related(rails_root, rel_path)
  local items = {}
  local seen = {}
  local function add(kind, rel, icon)
    if not rel or rel == "" or rel == rel_path or seen[rel] then
      return
    end
    local abs = rails_root .. "/" .. rel
    if project.file_exists(abs) then
      seen[rel] = true
      items[#items + 1] = {
        kind = kind,
        rel_path = rel,
        abs_path = abs,
        icon = icon or "code",
      }
    end
  end

  -- 1. Direct spec <-> implementation mapping
  if rel_path:match("^spec/.+_spec%.rb$") then
    local sub = rel_path:match("^spec/(.+)_spec%.rb$")
    if sub then
      add("Implementation", "app/" .. sub .. ".rb", "code")
      local lib_sub = sub:match("^lib/(.+)$")
      if lib_sub then
        add("Library", "lib/" .. lib_sub .. ".rb", "code")
      else
        add("Library", "lib/" .. sub .. ".rb", "code")
      end
    end
  else
    local spec_cands = rspec.spec_candidates_for_file(rel_path)
    for i = 1, #spec_cands do
      add("Spec", spec_cands[i], "terminal")
    end
  end

  -- 2. Resource-level related files (Model <-> Controller <-> Factory <-> Specs <-> Serializer/Policy)
  local stem = extract_stem(rel_path)
  local table_name = nil
  if stem then
    local dir = stem.dir
    local sing = stem.singular
    local plur = stem.plural
    local table_prefix = dir:gsub("/", "_")
    table_name = table_prefix .. plur

    add("Model", "app/models/" .. dir .. sing .. ".rb", "code")
    if dir ~= "" then
      add("Model", "app/models/" .. sing .. ".rb", "code")
    end

    add("Controller", "app/controllers/" .. dir .. plur .. "_controller.rb", "globe")
    add("Controller", "app/controllers/" .. dir .. sing .. "_controller.rb", "globe")
    if dir ~= "" then
      add("Controller", "app/controllers/" .. plur .. "_controller.rb", "globe")
    end

    add("Model Spec", "spec/models/" .. dir .. sing .. "_spec.rb", "terminal")
    add("Request Spec", "spec/requests/" .. dir .. plur .. "_spec.rb", "terminal")
    add("Request Spec", "spec/requests/" .. dir .. sing .. "_spec.rb", "terminal")
    add("Controller Spec", "spec/controllers/" .. dir .. plur .. "_controller_spec.rb", "terminal")
    add("System Spec", "spec/system/" .. dir .. plur .. "_spec.rb", "terminal")

    add("Factory", "spec/factories/" .. dir .. plur .. ".rb", "package")
    add("Factory", "spec/factories/" .. dir .. sing .. ".rb", "package")
    if dir ~= "" then
      add("Factory", "spec/factories/" .. plur .. ".rb", "package")
      add("Factory", "spec/factories/" .. sing .. ".rb", "package")
    end

    add("Serializer", "app/serializers/" .. dir .. sing .. "_serializer.rb", "code")
    add("Policy", "app/policies/" .. dir .. sing .. "_policy.rb", "code")
    add("Decorator", "app/decorators/" .. dir .. sing .. "_decorator.rb", "code")
    add("Form", "app/forms/" .. dir .. sing .. "_form.rb", "code")

    -- Common view templates
    local view_dir = "app/views/" .. dir .. plur
    if rex and rex.exec then
      local views = project.list_files(rails_root, view_dir, nil)
      for i = 1, math.min(#views, 10) do
        add("View", views[i], "document")
      end
    end
  end

  return items, table_name
end

---List browsable Rails source files (`app/**/*.rb`, `lib/**/*.rb`, `spec/factories/**/*.rb`) for Jump to Related.
---@param rails_root string
---@return string[]
function M.list_sources(rails_root)
  local out = {}
  local seen = {}
  local function append(files)
    for i = 1, #files do
      local f = files[i]
      if not seen[f] then
        seen[f] = true
        out[#out + 1] = f
      end
    end
  end
  append(project.list_files(rails_root, "app", ".rb"))
  append(project.list_files(rails_root, "lib", ".rb"))
  append(project.list_files(rails_root, "spec/factories", ".rb"))
  table.sort(out)
  return out
end

return M

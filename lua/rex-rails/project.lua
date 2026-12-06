local M = {}

local TERMINAL = "com.superlogical.terminal"

local IRREGULAR_SINGULAR = {
  people = "person",
  children = "child",
  men = "man",
  women = "woman",
  mice = "mouse",
  geese = "goose",
  feet = "foot",
  teeth = "tooth",
  oxen = "ox",
  indices = "index",
  matrices = "matrix",
  vertices = "vertex",
  analyses = "analysis",
  bases = "basis",
  diagnoses = "diagnosis",
  criteria = "criterion",
  phenomena = "phenomenon",
  quizzes = "quiz",
  media = "medium",
  data = "datum",
  news = "news",
  series = "series",
  species = "species",
  equipment = "equipment",
  information = "information",
  feedback = "feedback",
  sheep = "sheep",
  fish = "fish",
}

local IRREGULAR_PLURAL = {
  person = "people",
  child = "children",
  man = "men",
  woman = "women",
  mouse = "mice",
  goose = "geese",
  foot = "feet",
  tooth = "teeth",
  ox = "oxen",
  index = "indices",
  matrix = "matrices",
  vertex = "vertices",
  analysis = "analyses",
  basis = "bases",
  diagnosis = "diagnoses",
  criterion = "criteria",
  phenomenon = "phenomena",
  quiz = "quizzes",
  medium = "media",
  news = "news",
  series = "series",
  species = "species",
  equipment = "equipment",
  information = "information",
  feedback = "feedback",
  sheep = "sheep",
  fish = "fish",
}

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

local function block_cwd(block_id)
  local call_args = block_id and { block_id = block_id } or {}
  local proc, _ = rex.block.call(TERMINAL, "process", call_args)
  if type(proc) == "table" then
    if type(proc.foreground) == "table" and type(proc.foreground.cwd) == "string" and proc.foreground.cwd ~= "" then
      return proc.foreground.cwd, nil
    end
    if type(proc.child) == "table" and type(proc.child.cwd) == "string" and proc.child.cwd ~= "" then
      return proc.child.cwd, nil
    end
    if type(proc.ancestors) == "table" then
      for i = 1, #proc.ancestors do
        local anc = proc.ancestors[i]
        if type(anc) == "table" and type(anc.cwd) == "string" and anc.cwd ~= "" then
          return anc.cwd, nil
        end
      end
    end
  end

  local res, err = rex.block.call(TERMINAL, "pwd", call_args)
  if res then
    local raw = type(res) == "table" and (res.pwd or res.path) or res
    return M.normalize_pwd(raw), nil
  end
  return nil, err
end

local function sibling_rails_root(ctx)
  if type(ctx) ~= "table" or not ctx.block_id then
    return nil, nil
  end
  if type(rex) ~= "table" or type(rex.session) ~= "table" or rex.session.list_blocks == nil then
    return nil, nil
  end
  local res = rex.session.list_blocks({})
  local blocks = type(res) == "table" and res.blocks or nil
  if type(blocks) ~= "table" then
    return nil, nil
  end

  local window_id = nil
  for i = 1, #blocks do
    if blocks[i].block_id == ctx.block_id then
      window_id = blocks[i].window_id
      break
    end
  end
  if not window_id then
    return nil, nil
  end

  for i = 1, #blocks do
    local b = blocks[i]
    if b.window_id == window_id
      and b.block_id ~= ctx.block_id
      and (b.placement == nil or b.placement == "placed")
      and b.creator_name == TERMINAL
    then
      local other_cwd = block_cwd(b.block_id)
      local other_root = other_cwd and M.find_rails_root(other_cwd) or nil
      if other_root then
        return other_root, other_cwd
      end
    end
  end
  return nil, nil
end

---Resolve the current pane's working directory and enclosing Rails project root.
---Uses `process` (OS-level foreground/child/ancestor cwd) first, falling back to OSC 7 `pwd`,
---and finally to sibling terminal panes in the same Rex window/tab.
---@param ctx? table
---@return string? rails_root
---@return string? cwd
---@return string? err
---@return boolean? from_sibling
function M.current_rails_root(ctx)
  local cwd, err = block_cwd(nil)
  if cwd then
    local root = M.find_rails_root(cwd)
    if root then
      return root, cwd, nil, false
    end
  end

  local sibling_root, sibling_cwd = sibling_rails_root(ctx)
  if sibling_root then
    return sibling_root, sibling_cwd, nil, true
  end

  if cwd then
    return nil, cwd, "Not inside a Rails project (no Gemfile + config/application.rb above " .. cwd .. ").", false
  end
  if err then
    return nil, nil, "Could not read pane working directory: " .. tostring(err), false
  end
  return nil, nil, "Pane has no reported working directory.", false
end

---Return ordered candidate singular forms for a snake_case Rails identifier.
---@param word string
---@return string[]
function M.singularize_candidates(word)
  if type(word) ~= "string" or word == "" then
    return {}
  end

  local prefix, last = word:match("^(.*_)([^_]+)$")
  if not prefix then
    prefix, last = "", word
  end

  local out = {}
  local seen = {}
  local function add(s)
    if s and s ~= "" and not seen[s] then
      seen[s] = true
      out[#out + 1] = prefix .. s
    end
  end

  if IRREGULAR_SINGULAR[last] then
    add(IRREGULAR_SINGULAR[last])
    if last == "data" then
      add("data")
    end
    return out
  end

  if #last > 3 and last:match("ies$") then
    add((last:gsub("ies$", "y")))
    add((last:gsub("s$", "")))
  elseif last:match("sses$") or last:match("xes$") or last:match("zes$") or last:match("ches$") or last:match("shes$") then
    add((last:gsub("es$", "")))
    add((last:gsub("s$", "")))
  elseif last:match("statuses$") or last:match("buses$") or last:match("aliases$") or last:match("campuses$") then
    add((last:gsub("es$", "")))
  elseif last:match("ses$") then
    -- Ambiguous: `courses` -> `course` vs `statuses` -> `status`
    add((last:gsub("s$", "")))
    add((last:gsub("es$", "")))
  elseif last:match("ves$") then
    add((last:gsub("ves$", "f")))
    add((last:gsub("ves$", "fe")))
    add((last:gsub("s$", "")))
  elseif last:match("ss$") or last:match("us$") or last:match("is$") then
    add(last)
  elseif last:match("s$") then
    add((last:gsub("s$", "")))
  else
    add(last)
  end

  return out
end

---Best-guess singular form of a snake_case Rails identifier.
---@param word string
---@return string
function M.singularize(word)
  local cands = M.singularize_candidates(word)
  return cands[1] or word
end

---Best-guess plural form of a snake_case Rails identifier.
---@param word string
---@return string
function M.pluralize(word)
  if type(word) ~= "string" or word == "" then
    return word
  end
  local prefix, last = word:match("^(.*_)([^_]+)$")
  if not prefix then
    prefix, last = "", word
  end

  if IRREGULAR_PLURAL[last] then
    return prefix .. IRREGULAR_PLURAL[last]
  end
  if last:match("[^aeiou]y$") then
    return prefix .. last:gsub("y$", "ies")
  end
  if last:match("s$") or last:match("x$") or last:match("z$") or last:match("ch$") or last:match("sh$") then
    return prefix .. last .. "es"
  end
  return prefix .. last .. "s"
end

---Generate namespace path variants by replacing underscores with `/`.
---e.g. "admin_billing_invoice" -> { "admin_billing_invoice", "admin/billing_invoice", "admin/billing/invoice", "admin_billing/invoice" }
---@param s string
---@return string[]
local function namespace_variants(s)
  local parts = {}
  for part in s:gmatch("[^_]+") do
    parts[#parts + 1] = part
  end
  local out = { s }
  local seen = { [s] = true }
  local function add(v)
    if not seen[v] then
      seen[v] = true
      out[#out + 1] = v
    end
  end

  if #parts <= 1 then
    return out
  end

  -- Leading namespace splits: a/b_c, a/b/c
  for split = 1, #parts - 1 do
    local left = table.concat(parts, "/", 1, split)
    local right = table.concat(parts, "_", split + 1, #parts)
    add(left .. "/" .. right)
  end
  -- Single split at any boundary: a_b/c
  for split = 1, #parts - 1 do
    local left = table.concat(parts, "_", 1, split)
    local right = table.concat(parts, "_", split + 1, #parts)
    add(left .. "/" .. right)
  end
  -- All slashes
  add(table.concat(parts, "/"))
  return out
end

---Resolve existing model file(s) under `app/models/` for a database table name.
---@param root string
---@param table_name string
---@return string[] candidates
function M.model_candidates(root, table_name)
  local singulars = M.singularize_candidates(table_name)
  local found = {}
  local seen = {}
  for i = 1, #singulars do
    local variants = namespace_variants(singulars[i])
    for j = 1, #variants do
      local candidate = root .. "/app/models/" .. variants[j] .. ".rb"
      if not seen[candidate] and M.file_exists(candidate) then
        seen[candidate] = true
        found[#found + 1] = candidate
      end
    end
  end
  return found
end

---List relative file paths under `root/rel_dir` matching an optional suffix (e.g. ".rb").
---@param root string
---@param rel_dir string
---@param suffix? string
---@return string[]
function M.list_files(root, rel_dir, suffix)
  local target = rel_dir and rel_dir ~= "" and (root .. "/" .. rel_dir) or root
  local args = {
    "find",
    target,
    "(",
    "-name", ".git",
    "-o", "-name", "node_modules",
    "-o", "-name", "tmp",
    "-o", "-name", "log",
    ")",
    "-prune",
    "-o",
    "-type", "f",
  }
  if suffix and suffix ~= "" then
    args[#args + 1] = "-name"
    args[#args + 1] = "*" .. suffix
  end
  args[#args + 1] = "-print"
  local res = rex.exec(args, { cwd = root, timeout = 5 })
  if not res or not res.ok or not res.stdout then
    return {}
  end

  local prefix = root .. "/"
  local plen = #prefix
  local out = {}
  for line in res.stdout:gmatch("[^\r\n]+") do
    if line:sub(1, plen) == prefix then
      out[#out + 1] = line:sub(plen + 1)
    elseif line ~= "" then
      out[#out + 1] = line
    end
  end
  table.sort(out)
  return out
end

return M

local M = {}

local function shell_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.shell_quote(s)
  return shell_quote(s)
end

function M.copy_to_clipboard(text)
  local candidates = {
    { "pbcopy" },
    { "wl-copy" },
    { "xclip", "-selection", "clipboard" },
    { "xsel", "--clipboard", "--input" },
  }
  for i = 1, #candidates do
    local res, err = rex.exec(candidates[i], { stdin = text, stdout = false, stderr = false, timeout = 3 })
    if res and res.ok and not err then
      return true, candidates[i][1]
    end
  end
  return false, nil
end

---Open a new Rex split running a shell command (keeps the pane alive after exit when `keep_open` is true).
---@param ctx table
---@param opts { cwd: string, cmd?: string, label?: string, direction?: string, side?: string, focus?: boolean, keep_open?: boolean, shell?: string }
function M.open_split(ctx, opts)
  local shell = opts.shell or os.getenv("SHELL") or "/bin/zsh"
  local layout_opts = { cwd = opts.cwd }
  if opts.cmd and opts.cmd ~= "" then
    if opts.keep_open then
      layout_opts.command = { shell, "-lc", opts.cmd .. "; echo; exec " .. shell_quote(shell) .. " -l" }
    else
      layout_opts.command = { shell, "-lc", opts.cmd }
    end
  end

  return rex.session.new_split({
    anchor_id = ctx and ctx.block_id or nil,
    direction = opts.direction or "horizontal",
    side = opts.side or "after",
    focus = opts.focus ~= false,
    layout = rex.layout.block({
      flavor = "com.superlogical.terminal.shell",
      label = opts.label,
      options = layout_opts,
    }),
  })
end

local function resolve_editor(preferred, shell)
  if type(preferred) == "string" and preferred ~= "" then
    return preferred
  end
  local env_ed = os.getenv("EDITOR") or os.getenv("VISUAL")
  if type(env_ed) == "string" and env_ed ~= "" then
    return env_ed
  end
  shell = shell or os.getenv("SHELL") or "/bin/zsh"
  for _, cand in ipairs({ "nvim", "vim", "hx", "vi" }) do
    local res = rex.exec({ shell, "-lc", "command -v " .. cand }, { stdout = false, stderr = false, timeout = 2 })
    if res and res.ok then
      return cand
    end
  end
  return "vi"
end

function M.resolve_editor(preferred, shell)
  return resolve_editor(preferred, shell)
end

---Open a file (optionally at a specific line number) in a split pane using $EDITOR or leaf.
---@param ctx table
---@param opts { cwd: string, file: string, line?: integer, mode?: "editor"|"leaf", editor?: string, shell?: string }
function M.open_file(ctx, opts)
  local cmd
  local label = opts.file:match("([^/]+)$") or opts.file
  if opts.mode == "leaf" then
    cmd = "leaf open " .. shell_quote(opts.file)
  else
    local editor = resolve_editor(opts.editor, opts.shell)
    local base = editor:match("([^/%s]+)$") or editor
    if base == "code" or base == "cursor" then
      local target = opts.line and (opts.file .. ":" .. tostring(opts.line)) or opts.file
      rex.exec({ editor, "-g", target }, { cwd = opts.cwd, stdout = false, stderr = false, timeout = 5 })
      return
    elseif opts.line and (base == "nvim" or base == "vim" or base == "vi") then
      cmd = editor .. " +" .. tostring(opts.line) .. " " .. shell_quote(opts.file)
    elseif opts.line and (base == "hx" or base == "helix") then
      cmd = editor .. " " .. shell_quote(opts.file .. ":" .. tostring(opts.line))
    else
      cmd = editor .. " " .. shell_quote(opts.file)
    end
  end

  return M.open_split(ctx, {
    cwd = opts.cwd,
    cmd = cmd,
    label = label,
    direction = "horizontal",
    side = "after",
    focus = true,
    keep_open = false,
    shell = opts.shell,
  })
end

return M

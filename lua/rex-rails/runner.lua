local M = {}

local GUI_EDITORS = {
  code = true,
  ["code-insiders"] = true,
  cursor = true,
  zed = true,
  subl = true,
}

local detected_editor_cache = {}

local function shell_quote(s)
  return "'" .. tostring(s):gsub("'", "'\\''") .. "'"
end

function M.shell_quote(s)
  return shell_quote(s)
end

---Split an editor command string (e.g. `code --wait` or `"/path/to/nvim" -u NONE`) into argv tokens.
---@param cmd string
---@return string[]
function M.split_command(cmd)
  local tokens = {}
  if type(cmd) ~= "string" then
    return tokens
  end
  local i = 1
  local len = #cmd
  while i <= len do
    while i <= len and cmd:sub(i, i):match("%s") do
      i = i + 1
    end
    if i > len then
      break
    end
    local buf = {}
    local quote = nil
    while i <= len do
      local ch = cmd:sub(i, i)
      if quote then
        if ch == "\\" and quote == '"' and i < len then
          i = i + 1
          buf[#buf + 1] = cmd:sub(i, i)
        elseif ch == quote then
          quote = nil
        else
          buf[#buf + 1] = ch
        end
      else
        if ch == "'" or ch == '"' then
          quote = ch
        elseif ch == "\\" and i < len then
          i = i + 1
          buf[#buf + 1] = cmd:sub(i, i)
        elseif ch:match("%s") then
          break
        else
          buf[#buf + 1] = ch
        end
      end
      i = i + 1
    end
    tokens[#tokens + 1] = table.concat(buf)
  end
  return tokens
end

---Parse an editor command string into `{ bin, base, args, raw, is_gui }`.
---@param editor_str string
---@return table
function M.parse_editor_command(editor_str)
  local tokens = M.split_command(editor_str or "")
  local bin = tokens[1] or "vi"
  local args = {}
  for i = 2, #tokens do
    args[#args + 1] = tokens[i]
  end
  local base = bin:match("([^/]+)$") or bin
  return {
    bin = bin,
    base = base,
    args = args,
    raw = editor_str,
    is_gui = GUI_EDITORS[base] == true,
  }
end

function M.shell_args(opts)
  if opts and type(opts.shell_args) == "table" and #opts.shell_args > 0 then
    return opts.shell_args
  end
  return { "-lc" }
end

function M.build_shell_argv(shell, cmd, opts)
  local argv = { shell }
  local sargs = M.shell_args(opts)
  for i = 1, #sargs do
    argv[#argv + 1] = sargs[i]
  end
  argv[#argv + 1] = cmd
  return argv
end

function M.copy_to_clipboard(text)
  local pbcopy_env = {
    LC_ALL = false,
    LC_CTYPE = "UTF-8",
    LANG = "en_US.UTF-8",
  }
  local candidates = {
    { argv = { "/usr/bin/pbcopy" }, env = pbcopy_env, label = "pbcopy" },
    { argv = { "pbcopy" }, env = pbcopy_env, label = "pbcopy" },
    { argv = { "wl-copy" }, label = "wl-copy" },
    { argv = { "xclip", "-selection", "clipboard" }, label = "xclip" },
    { argv = { "xsel", "--clipboard", "--input" }, label = "xsel" },
  }
  for i = 1, #candidates do
    local c = candidates[i]
    local res, err = rex.exec(c.argv, {
      stdin = text,
      env = c.env,
      stdout = false,
      stderr = false,
      timeout = 3,
    })
    if res and res.ok and not err then
      return true, c.label
    end
  end
  return false, nil
end

---Open a new Rex split running a shell command (keeps the pane alive after exit when `keep_open` is true).
---@param ctx table
---@param opts { cwd: string, cmd?: string, label?: string, direction?: string, side?: string, focus?: boolean, keep_open?: boolean, shell?: string, shell_args?: string[] }
function M.open_split(ctx, opts)
  local shell = opts.shell or os.getenv("SHELL") or "/bin/zsh"
  local layout_opts = { cwd = opts.cwd }
  if opts.cmd and opts.cmd ~= "" then
    if opts.keep_open then
      layout_opts.command = M.build_shell_argv(shell, opts.cmd .. "; echo; exec " .. shell_quote(shell) .. " -l", opts)
    else
      layout_opts.command = M.build_shell_argv(shell, opts.cmd, opts)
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

---Resolve the effective editor command, caching PATH auto-detection per shell.
---@param preferred? string
---@param shell? string
---@param opts? table
---@return string
function M.resolve_editor(preferred, shell, opts)
  if type(preferred) == "string" and preferred ~= "" then
    return preferred
  end
  local env_ed = os.getenv("EDITOR") or os.getenv("VISUAL")
  if type(env_ed) == "string" and env_ed ~= "" then
    return env_ed
  end
  shell = shell or os.getenv("SHELL") or "/bin/zsh"
  if detected_editor_cache[shell] then
    return detected_editor_cache[shell]
  end
  local probe = "for e in nvim vim hx vi; do command -v \"$e\" >/dev/null 2>&1 && { printf '%s' \"$e\"; exit 0; }; done; printf 'vi'"
  local res = rex.exec(M.build_shell_argv(shell, probe, opts), { stderr = false, timeout = 3 })
  local found = "vi"
  if res and res.ok and type(res.stdout) == "string" then
    local last = nil
    for line in res.stdout:gmatch("[^\r\n]+") do
      local trimmed = line:gsub("^%s+", ""):gsub("%s+$", "")
      if trimmed ~= "" then
        last = trimmed
      end
    end
    if last and last ~= "" then
      found = last
    end
  end
  detected_editor_cache[shell] = found
  return found
end

function M.clear_editor_cache()
  detected_editor_cache = {}
end

---Build the shell command string for opening a file (optionally at a line) in an editor or leaf.
---@param opts { file: string, line?: integer, mode?: "editor"|"leaf", editor?: string, shell?: string, shell_args?: string[] }
---@return string cmd
---@return boolean is_gui
function M.build_open_command(opts)
  if opts.mode == "leaf" then
    return "leaf open " .. shell_quote(opts.file), false
  end

  local editor_str = M.resolve_editor(opts.editor, opts.shell, opts)
  local parsed = M.parse_editor_command(editor_str)
  local parts = { shell_quote(parsed.bin) }
  for i = 1, #parsed.args do
    parts[#parts + 1] = shell_quote(parsed.args[i])
  end

  local base = parsed.base
  if base == "code" or base == "code-insiders" or base == "cursor" then
    local target = opts.line and (opts.file .. ":" .. tostring(opts.line)) or opts.file
    parts[#parts + 1] = "-g"
    parts[#parts + 1] = shell_quote(target)
    return table.concat(parts, " "), true
  elseif base == "zed" or base == "subl" then
    local target = opts.line and (opts.file .. ":" .. tostring(opts.line)) or opts.file
    parts[#parts + 1] = shell_quote(target)
    return table.concat(parts, " "), true
  elseif opts.line and (base == "nvim" or base == "vim" or base == "vi") then
    parts[#parts + 1] = "+" .. tostring(opts.line)
    parts[#parts + 1] = shell_quote(opts.file)
    return table.concat(parts, " "), false
  elseif opts.line and (base == "hx" or base == "helix") then
    parts[#parts + 1] = shell_quote(opts.file .. ":" .. tostring(opts.line))
    return table.concat(parts, " "), false
  else
    parts[#parts + 1] = shell_quote(opts.file)
    return table.concat(parts, " "), false
  end
end

---Open a file (optionally at a specific line number) in a split pane using $EDITOR or leaf,
---or directly via GUI editor CLI when configured to code/cursor/zed/subl.
---@param ctx table
---@param opts { cwd: string, file: string, line?: integer, mode?: "editor"|"leaf", editor?: string, shell?: string, shell_args?: string[], split_direction?: string, direction?: string }
function M.open_file(ctx, opts)
  local cmd, is_gui = M.build_open_command(opts)
  local label = opts.file:match("([^/]+)$") or opts.file

  if is_gui then
    local shell = opts.shell or os.getenv("SHELL") or "/bin/zsh"
    local res, err = rex.exec(M.build_shell_argv(shell, cmd, opts), { cwd = opts.cwd, timeout = 5 })
    if not res or not res.ok then
      local detail = err or (res and (res.stderr ~= "" and res.stderr or res.stdout)) or "unknown error"
      if rex.log then
        rex.log("warn", "rex-rails: failed to open GUI editor: " .. tostring(detail))
      end
    end
    return res, err
  end

  return M.open_split(ctx, {
    cwd = opts.cwd,
    cmd = cmd,
    label = label,
    direction = opts.direction or opts.split_direction or "horizontal",
    side = "after",
    focus = true,
    keep_open = false,
    shell = opts.shell,
    shell_args = opts.shell_args,
  })
end

return M

-- Shared helpers for actions.lua: the Rex counterparts of the tmux building
-- blocks tmux.conf leans on (#{pane_current_path}, display-popup,
-- split-window -c, send-keys). Everything here runs inside an action's `run`,
-- never at load time, except the fish lookup below.

local M = {}

M.TERMINAL = "com.superlogical.terminal"
M.SHELL = "com.superlogical.terminal.shell"

-- Why fish by absolute path: commands are fish functions (fworktree, ...), so
-- they run as `fish -c CMD`. Rex's default login shell would start fish twice
-- (~70ms per popup); shell = "none" starts it once, but then fish must be
-- found without a PATH, which differs per machine. The mise path is where the
-- devbox installs fish (devbox/provision/20-user.sh).
local function find_fish()
  local home = os.getenv("HOME") or ""
  local candidates = {
    os.getenv("SHELL"),
    "/opt/homebrew/bin/fish",
    "/usr/local/bin/fish",
    home .. "/.local/share/mise/installs/aqua-fish-shell-fish-shell/latest/fish",
    "/usr/bin/fish",
  }
  for _, path in ipairs(candidates) do
    if path and path:match("/fish$") then
      local f = io.open(path, "r")
      if f then
        f:close()
        return path
      end
    end
  end
end

M.FISH = find_fish()

-- Single-quote a string for fish: inside '...' only \ and ' are special.
function M.quote(s)
  return "'" .. tostring(s):gsub("\\", "\\\\"):gsub("'", "\\'") .. "'"
end

-- Terminal options that run CMD (fish syntax) through `fish -c`. Without a
-- known fish binary, fall back to the login shell finding fish on its PATH.
function M.fish_options(cmd, cwd)
  local opts = { cwd = cwd }
  if M.FISH then
    opts.shell = "none"
    opts.command = { M.FISH, "-c", cmd }
  else
    opts.command = { "fish", "-c", cmd }
  end
  return opts
end

-- Run CMD through fish and return its trimmed stdout, or nil. Through fish so
-- the PATH from conf.d applies: an app-started server has a bare PATH.
function M.sh(cmd, opts)
  local argv = { M.FISH or "fish", "-c", cmd }
  local r = rex.exec(argv, opts or { timeout = 20 })
  if r == nil or not r.ok then
    return nil
  end
  return (r.stdout:gsub("%s+$", ""))
end

local function url_decode(s)
  return (s:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

-- tmux's #{pane_current_path}: the working directory of the block's
-- foreground process (nvim, a shell, ...), else the last directory the shell
-- reported with OSC 7 (file://host/path).
function M.block_cwd(block_id)
  if block_id == nil then
    return nil
  end
  local p = rex.block.call(M.TERMINAL, "process", { block_id = block_id })
  if p and p.foreground and p.foreground.cwd then
    return p.foreground.cwd
  end
  local w = rex.block.call(M.TERMINAL, "pwd", { block_id = block_id })
  if w and w.pwd then
    return url_decode((w.pwd:gsub("^file://[^/]*", "")))
  end
  return nil
end

-- Name of the block's foreground process, such as "nvim" or "fish".
function M.foreground_name(block_id)
  local p = block_id and rex.block.call(M.TERMINAL, "process", { block_id = block_id })
  return p and p.foreground and p.foreground.name or nil
end

-- Whether the block sits in a floating layer, that is a popup.
function M.in_floating_layer(block_id)
  local view = rex.session.view({}) or {}
  for _, win in ipairs(view.windows or {}) do
    for _, layer in ipairs(win.layers or {}) do
      if layer.kind == "floating" then
        for _, b in ipairs(layer.blocks or {}) do
          if b.block_id == block_id then
            return true
          end
        end
      end
    end
  end
  return false
end

-- Prefix for popup commands: hands the client that pressed the key to the rex
-- CLI inside, so `rex do session.select` in the fish functions switches that
-- app (several apps can be connected: the Mac, an iPad). Only for keys and the
-- palette: from the CLI, ctx.client_id is the CLI itself.
local function client_env(ctx)
  if ctx.client_id and (ctx.origin == "key" or ctx.origin == "palette") then
    return "set -gx REX_CLIENT " .. M.quote(ctx.client_id) .. "; "
  end
  return ""
end

-- tmux display-popup. A floating layer, centred, holding one terminal that
-- closes when its command exits.
--   cmd    fish command line
--   w, h   size as fractions of the window (tmux -w55% -h30% = 0.55, 0.30)
--   cwd    directory, or true for the focused block's (tmux -d '#{pane_current_path}')
--   hold   keep the popup open when cmd fails, so the error stays readable
--          (tmux -EE). Without it Rex still keeps a failure under 250ms open.
--   label  pane label, shown in the pane header (tmux -T)
function M.popup(ctx, opts)
  local w, h = opts.w or 0.55, opts.h or 0.3
  local cwd = opts.cwd
  if cwd == true then
    cwd = M.block_cwd(ctx.block_id)
  end
  local cmd = client_env(ctx) .. opts.cmd
  if opts.hold then
    cmd = cmd
      .. "; set -l rc $status; if test $rc -ne 0; echo; "
      .. 'read -n1 -P "[exited $rc - press a key to close] "; end'
  end
  local r, err = rex.session.new_layer({
    bounds = { (1 - w) / 2, (1 - h) / 2, w, h },
    focus = true,
    layout = rex.layout.block({
      flavor = M.SHELL,
      label = opts.label,
      options = M.fish_options(cmd, cwd),
    }),
  })
  if err ~= nil then
    error(err, 0)
  end
  return r
end

-- tmux split-window -c '#{pane_current_path}' [cmd]. direction is "right"
-- (side by side, tmux -h) or "down" (stacked, tmux -v). Without cmd the new
-- block runs an interactive login shell.
function M.split(ctx, direction, cmd)
  local cwd = M.block_cwd(ctx.block_id)
  local options = cmd and M.fish_options(cmd, cwd) or { cwd = cwd }
  local r, err = rex.session.new_split({
    anchor_id = ctx.block_id,
    direction = direction == "down" and "vertical" or "horizontal",
    side = "after",
    focus = true,
    layout = rex.layout.block({ flavor = M.SHELL, options = options }),
  })
  if err ~= nil then
    error(err, 0)
  end
  return r
end

-- tmux new-window [-n label] -c '#{pane_current_path}' [cmd].
function M.new_window(ctx, label, cmd)
  local cwd = M.block_cwd(ctx.block_id)
  local options = cmd and M.fish_options(cmd, cwd) or { cwd = cwd }
  local r, err = rex.session.new_window({
    window_label = label,
    layout = rex.layout.block({ flavor = M.SHELL, options = options }),
  })
  if err ~= nil then
    error(err, 0)
  end
  return r
end

-- tmux send-keys TEXT Enter, into the focused block.
function M.send_line(ctx, text)
  rex.block.call(M.TERMINAL, "write", { block_id = ctx.block_id, data = text .. "\r" })
end

-- Session ID for an exact label, or nil.
function M.session_by_label(label)
  local list = rex.call("session.list") or {}
  for _, s in ipairs(list.sessions or {}) do
    if s.label == label then
      return s.session_id
    end
  end
  return nil
end

-- Show a session in the app that ran the action (tmux switch-client). Queued:
-- the client performs it after `run` returns.
function M.select_session(session_id)
  rex.client.queue("session.select", { session_id = session_id })
end

return M

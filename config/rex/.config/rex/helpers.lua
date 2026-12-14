-- Shared helpers for actions.lua: the pane's directory, popups, splits and
-- tabs there, and typing into a pane. Everything here runs inside an action's
-- `run`, never at load time, except the fish lookup below.
--
-- Rex for Mac runs every action on the Mac, from the Mac server's config,
-- also for a session on the devbox. Then ctx.server is set: rex.session and
-- rex.block calls go to the devbox, while rex.exec, io and os.getenv stay on
-- the Mac. So paths come from the session's own terminal, and commands run
-- on the session's machine with rex.exec.session (M.session_exec).

local M = {}

M.TERMINAL = "com.superlogical.terminal"
M.SHELL = "com.superlogical.terminal.shell"

-- Why fish by absolute path: commands are fish functions (agent_mention, ...), so
-- they run as `fish -c CMD`. Rex's default login shell would start fish twice
-- (~70ms per popup); shell = "none" starts it once, but then fish must be
-- found without a PATH, which differs per machine. The mise path is where the
-- devbox installs fish (devbox/provision/20-user.sh). This is the fish of the
-- machine that loaded the config, for sessions on that machine.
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
  -- backslashes first, so the ones added for quotes are not doubled
  return "'" .. tostring(s):gsub("\\", "\\\\"):gsub("'", "\\'") .. "'"
end

-- Program name for a pane's title: the basename of CMD's first word, as
-- fish_title does ("lazygit", "hunk", "gh").
function M.command_name(cmd)
  -- the first run of characters that are not blanks or ; | &
  local word = tostring(cmd):match("^%s*([^%s;|&]+)") or ""
  -- what follows the last slash
  return word:match("([^/]+)$") or word
end

-- Terminal options that run CMD (fish syntax) through `fish -c`. Without a
-- fish path, the login shell finds fish on its PATH. The pane's title is set
-- first, to TITLE or CMD's program name: `fish -c` never runs fish_title, and
-- without job control Rex sees fish as the foreground process, so the pane
-- would show "fish" while lazygit or hunk runs. Programs that set their own
-- title (nvim with 'title', pi) replace it.
function M.fish_options(cmd, cwd, fish, title)
  title = title or M.command_name(cmd)
  if title ~= "" then
    -- OSC 2 (ESC ] 2 ; TITLE BEL) sets the terminal's title
    cmd = "printf '\\033]2;%s\\007' " .. M.quote(title) .. "; " .. cmd
  end
  if fish then
    return { cwd = cwd, shell = "none", command = { fish, "-c", cmd } }
  end
  return { cwd = cwd, command = { "fish", "-c", cmd } }
end

-- Run ARGV on the machine of the action's session (the Mac or the devbox)
-- and return its trimmed output, or nil and a reason when it fails.
-- rex.exec.session runs it in a hidden terminal there, with the PATH of the
-- login shell. The output is what that terminal shows: stdout and stderr
-- together, without colors. opts: block (start in the working directory of
-- that block's foreground program), cwd, env, timeout (seconds, default 10).
function M.session_exec(argv, opts)
  opts = opts or {}
  local r, err = rex.exec.session(argv, {
    block = opts.block,
    cwd = opts.cwd,
    env = opts.env,
    timeout = opts.timeout or 10,
  })
  if r == nil then
    return nil, err
  end
  if not r.ok then
    return nil, r.timed_out and "timed out" or r.output
  end
  return (r.output:gsub("%s+$", ""))
end

-- Decode the %XX escapes of a file URL's path (%20 is a space).
local function url_decode(s)
  -- %% is a literal %, then two hex digits
  return (s:gsub("%%(%x%x)", function(hex)
    return string.char(tonumber(hex, 16))
  end))
end

-- Fish: the working directory of PID or, when it cannot be read (login, which
-- runs as root), of its oldest readable descendant. A pane started with a
-- command (`fish -c pi`) has no job control, so its foreground process group
-- is login's and Rex reports login as the foreground process.
-- A breadth-first walk: PID first, then its children, grandchildren, ...
function M.cwd_of_tree_cmd(pid)
  return table.concat({
    "set -l queue " .. tostring(pid),
    -- every process as "PID PPID", read once
    "set -l tree (ps -A -o pid= -o ppid=)",
    "while set -q queue[1]",
    "  set -l p $queue[1]",
    "  set -e queue[1]",
    "  set -l d",
    -- Linux: /proc/PID/cwd; macOS: lsof's cwd entry, the n-prefixed line
    "  if test -d /proc/$p",
    "    set d (readlink /proc/$p/cwd 2>/dev/null)",
    "  else",
    "    set d (lsof -a -p $p -d cwd -Fn 2>/dev/null | string replace -rf '^n' '')",
    "  end",
    '  if test -n "$d"',
    "    echo $d",
    "    exit 0",
    "  end",
    -- queue the children: the lines whose PPID is p
    "  for l in $tree",
    "    set -l f (string split -n ' ' -- $l)",
    '    test "$f[2]" = $p; and set -a queue $f[1]',
    "  end",
    "end",
    "exit 1",
  }, "\n")
end

-- The focused block's machine, read from its terminal:
--   cwd   the working directory of the foreground process (nvim, a shell,
--         ...), else the last directory the shell reported with OSC 7
--         (file://host/path), else the walk of cwd_of_tree_cmd
--   fish  the fish for commands there: the pane's shell when it is fish,
--         else M.FISH for a session on this machine
--   home  the home directory there
function M.block_info(ctx)
  local info = { fish = not ctx.server and M.FISH or nil }
  if ctx.block_id == nil then
    return info
  end
  local p = rex.block.call(M.TERMINAL, "process", { block_id = ctx.block_id }) or {}
  info.home = p.home
  if p.child and p.child.name == "fish" and p.child.invoked_path then
    info.fish = p.child.invoked_path
  end
  if p.foreground and p.foreground.cwd then
    info.cwd = p.foreground.cwd
  else
    local w = rex.block.call(M.TERMINAL, "pwd", { block_id = ctx.block_id })
    if w and w.pwd then
      -- drop file://host, keeping the path
      info.cwd = url_decode((w.pwd:gsub("^file://[^/]*", "")))
    end
  end
  local root = p.foreground or p.child
  if info.cwd == nil and root and root.pid then
    local d = M.session_exec({ "fish", "-c", M.cwd_of_tree_cmd(root.pid) })
    if d and d ~= "" then
      info.cwd = d
    end
  end
  return info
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

-- Prefix for popup commands: hands the client that pressed the key to the
-- programs inside as REX_CLIENT, which `rex -C` reads. gh-dash passes it on to
-- the gh_pr_review action (client="$REX_CLIENT"), so the PR's session shows
-- in that app (several apps can be connected: the Mac, an iPad). Only for keys
-- and the palette: from the CLI, ctx.client_id is the CLI itself. For a
-- session on another server it names the app on this server, so it is left
-- out there.
local function client_env(ctx)
  if ctx.client_id and not ctx.server and (ctx.origin == "key" or ctx.origin == "palette") then
    return "set -gx REX_CLIENT " .. M.quote(ctx.client_id) .. "; "
  end
  return ""
end

-- A popup: a floating layer, centred, holding one terminal that closes when
-- its command exits.
--   cmd    fish command line
--   w, h   size as fractions of the window (0.55, 0.30 = 55% x 30%)
--   cwd    directory, or true for the focused block's
--   hold   keep the popup open when cmd fails, so the error stays readable.
--          Without it Rex still keeps a failure under 250ms open.
--   label  pane label, shown in the pane header
--   title  terminal title, the tab's name; defaults to cmd's program name
function M.popup(ctx, opts)
  local w, h = opts.w or 0.55, opts.h or 0.3
  local info = M.block_info(ctx)
  local cwd = opts.cwd
  if cwd == true then
    cwd = info.cwd
  end
  local cmd = client_env(ctx) .. opts.cmd
  if opts.hold then
    -- on a non-zero status, wait for a key before the popup closes
    cmd = cmd
      .. "; set -l rc $status; if test $rc -ne 0; echo; "
      .. 'read -n1 -P "[exited $rc - press a key to close] "; end'
  end
  local r, err = rex.session.new_layer({
    -- x, y, width, height as fractions of the window: centred
    bounds = { (1 - w) / 2, (1 - h) / 2, w, h },
    focus = true,
    layout = rex.layout.block({
      flavor = M.SHELL,
      label = opts.label,
      options = M.fish_options(cmd, cwd, info.fish, opts.title or M.command_name(opts.cmd)),
    }),
  })
  if err ~= nil then
    error(err, 0)
  end
  return r
end

-- A split in the focused block's directory, running cmd. direction is "right"
-- (side by side) or "down" (stacked). Without cmd the new block runs an
-- interactive login shell.
function M.split(ctx, direction, cmd)
  local info = M.block_info(ctx)
  local options = cmd and M.fish_options(cmd, info.cwd, info.fish) or { cwd = info.cwd }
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

-- A new tab, optionally labelled, in the focused block's directory, running
-- cmd. The app keeps showing its selected tab, so it is asked to go to the
-- new one. It learns of the tab from a server event, and a go-to-tab that
-- arrives first fails as "not available", so the action waits a moment
-- before returning.
function M.new_window(ctx, label, cmd)
  local info = M.block_info(ctx)
  local options = cmd and M.fish_options(cmd, info.cwd, info.fish) or { cwd = info.cwd }
  local r, err = rex.session.new_window({
    window_label = label,
    layout = rex.layout.block({ flavor = M.SHELL, options = options }),
  })
  if err ~= nil then
    error(err, 0)
  end
  -- client.tab.goto takes the tab's position, not its ID
  local view = rex.session.view({}) or {}
  for i, win in ipairs(view.windows or {}) do
    if win.window_id == r.window_id then
      rex.exec({ "sleep", ctx.server and "0.3" or "0.15" })
      rex.client.queue("client.tab.goto", { index = i })
      break
    end
  end
  return r
end

-- Types TEXT and Enter into the focused block.
function M.send_line(ctx, text)
  rex.block.call(M.TERMINAL, "write", { block_id = ctx.block_id, data = text .. "\r" })
end

-- A session on the server of the action's session, labelled LABEL, with one
-- tab per entry of WINDOWS: { label, cmd, cwd, title }. cmd is a fish command
-- line; without it the tab runs an interactive shell. title is the terminal
-- title while cmd runs, cmd's program name by default (fish_options). ACTIVE is the index of the
-- tab to show, the last by default. Returns the session's ID.
function M.new_session(ctx, label, windows, active)
  local fish = M.block_info(ctx).fish
  local initial = {}
  for _, w in ipairs(windows) do
    local options = w.cmd and M.fish_options(w.cmd, w.cwd, fish, w.title) or { cwd = w.cwd }
    table.insert(initial, {
      window_label = w.label,
      layout = rex.layout.block({ flavor = M.SHELL, options = options }),
    })
  end
  local r, err = rex.call("session.create", { label = label, initial_windows = initial })
  if err ~= nil then
    error(err, 0)
  end
  -- session.create activates the last tab. An action can only change its own
  -- session (other sessions answer "stream is not attached"), so the rex CLI
  -- on the session's machine, which attaches, focuses the tab. If that
  -- fails, the last tab stays active.
  local win = active and active ~= #initial and r.initial_windows[active]
  if win then
    M.session_exec({ "rex", "window", "focus", "-s", r.session_id, win.window_id })
  end
  return r.session_id
end

-- The ID of the first session in a session.list result whose label is
-- exactly LABEL, or nil.
local function find_label(list, label)
  for _, s in ipairs((list or {}).sessions or {}) do
    if s.label == label then
      return s.session_id
    end
  end
end

-- Session ID for an exact label and the server that holds it (nil for this
-- one), or nil. The current session's server comes first, so `base`, which
-- both machines have, stays on the current machine; then the other hosts.
-- From a devbox session the Mac's own sessions are out of reach: rex.call
-- goes to the devbox and rex.servers() lists only the remote hosts.
function M.session_by_label(ctx, label)
  local id = find_label(rex.call("session.list"), label)
  if id then
    return id, ctx.server
  end
  for _, server in ipairs(rex.servers() or {}) do
    if server ~= ctx.server then
      id = find_label(rex.server(server).call("session.list"), label)
      if id then
        return id, server
      end
    end
  end
end

-- The app's client on SERVER (nil for this one): the one attached to the
-- action's session there, else the first app.
local function find_app(ctx, server)
  local call = server and rex.server(server).call or rex.call
  local list, err = call("client.list")
  if err ~= nil then
    error(err, 0)
  end
  local first
  -- an app (not a CLI or script) attached to the action's session wins
  for _, c in ipairs(list.clients or {}) do
    if c.info and c.info.kind == "app" then
      first = first or c.client_id
      for _, sid in ipairs(c.session_ids or {}) do
        if server == ctx.server and sid == ctx.session_id then
          return c.client_id
        end
      end
    end
  end
  return first
end

-- Show a session in the app that ran the action.
-- server is the host that holds the session, nil for this one. client is the
-- app to show it in, found when left out. A key or the palette queue
-- session.select for the app that pressed it. The app looks up a queued
-- session.select on this server only, and from the CLI (rex do) the client is
-- the CLI itself, so these cases ask the app through the server that holds
-- the session (client.perform), which needs Remote Control on in Rex's
-- Settings > General.
function M.select_session(ctx, session_id, server, client)
  local from_app = ctx.origin == "key" or ctx.origin == "palette"
  if server == nil and client == nil and from_app then
    rex.client.queue("session.select", { session_id = session_id })
    return
  end
  client = client or find_app(ctx, server)
  if client == nil then
    error("no Rex app connected to " .. (server or "this server"), 0)
  end
  local call = server and rex.server(server).call or rex.call
  local _, err = call("client.perform", {
    client_id = client,
    action = "session.select",
    args = { session_id = session_id },
  })
  if err ~= nil then
    error(tostring(err) .. " (is Remote Control on in Rex's Settings > General?)", 0)
  end
end

return M

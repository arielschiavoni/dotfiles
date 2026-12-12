-- Custom actions: what Rex has no single built-in action for. keys.lua binds
-- them; each also shows up in the command palette (category "Custom") and
-- runs from the CLI with `rex do NAME key=value`.

local h = require("helpers")

local CATEGORY = "Custom"

-- Popups ---------------------------------------------------------------------

-- A floating popup. The bindings pass fixed arguments; nvim calls it from
-- the CLI for the leaf preview (lua/ariel/markdown.lua):
--   rex do popup cmd='leaf README.md' cwd=/path w=1 h=1
rex.action({
  name = "popup",
  title = "Popup: Run Command",
  category = CATEGORY,
  description = "Run a fish command in a floating pane that closes when it exits.",
  args = {
    cmd = "string",
    w = "number?",
    h = "number?",
    cwd = "string?",
    here = "boolean?",
    hold = "boolean?",
    label = "string?",
    title = "string?",
  },
  run = function(ctx, args)
    h.popup(ctx, {
      cmd = args.cmd,
      w = args.w,
      h = args.h,
      cwd = args.here and true or args.cwd,
      hold = args.hold,
      label = args.label,
      title = args.title,
    })
  end,
})

-- prefix o f / prefix o r: agent_mention needs the target block, the one that
-- was focused when the key was pressed.
rex.action({
  name = "agent_mention",
  title = "Agent: Mention Files",
  category = CATEGORY,
  args = { mode = "string" },
  run = function(ctx, args)
    h.popup(ctx, {
      cmd = "agent_mention " .. h.quote(args.mode) .. " " .. h.quote(ctx.block_id),
      w = 0.55,
      h = 0.5,
      hold = true,
      label = "@" .. args.mode,
    })
  end,
})

-- Panes and windows ----------------------------------------------------------

-- prefix - / prefix |, and the agent splits (prefix o): a split beside the
-- focused pane, in its directory, optionally running a command.
rex.action({
  name = "split",
  title = "Split in Current Directory",
  category = CATEGORY,
  description = "Split the focused pane (right or down), in its directory, optionally running a fish command.",
  args = { direction = "string", cmd = "string?" },
  run = function(ctx, args)
    h.split(ctx, args.direction, args.cmd)
  end,
})

-- prefix T: tuicr beside the pane, zoomed.
rex.action({
  name = "split_zoomed",
  title = "Split and Zoom",
  category = CATEGORY,
  args = { cmd = "string" },
  run = function(ctx, args)
    local r = h.split(ctx, "right", args.cmd)
    rex.session.zoom_block({ block_id = r.block_ids[1], zoom = true })
  end,
})

-- prefix c / prefix ,: a new tab in the focused pane's directory, optionally
-- labelled and running a command.
rex.action({
  name = "new_window",
  title = "New Tab in Current Directory",
  category = CATEGORY,
  args = { label = "string?", cmd = "string?" },
  run = function(ctx, args)
    h.new_window(ctx, args.label, args.cmd)
  end,
})

-- Types TEXT and Enter into the pane. For functions that set variables in the
-- calling shell (aws_login, github_token_pick): a popup runs its own shell.
rex.action({
  name = "send_line",
  title = "Type a Command",
  category = CATEGORY,
  args = { text = "string" },
  run = function(ctx, args)
    h.send_line(ctx, args.text)
  end,
})

-- prefix @: clear the scrollback.
rex.action({
  name = "clear_history",
  title = "Clear Scrollback",
  category = CATEGORY,
  run = function(ctx)
    rex.block.call(h.TERMINAL, "clear", { block_id = ctx.block_id })
  end,
})

-- prefix H/J/K/L. Rex has no repeat time for a key sequence, so the first
-- press resizes and enters the exclusive `resize` mode, where H/J/K/L keep
-- resizing until Escape or Enter (keys.lua).
rex.action({
  name = "resize_repeat",
  title = "Resize Pane (repeatable)",
  category = CATEGORY,
  args = { direction = "string" },
  run = function(_, args)
    rex.client.queue("pane.resize", { direction = args.direction, amount = 5 })
    rex.client.queue("client.mode.enter", { name = "resize" })
  end,
})

-- The window of a session.view result that holds BLOCK_ID, in any layer,
-- else the active window.
local function window_for_block(view, block_id)
  local windows = view.windows or {}
  if block_id ~= nil then
    for _, win in ipairs(windows) do
      for _, layer in ipairs(win.layers or {}) do
        for _, b in ipairs(layer.blocks or {}) do
          if b.block_id == block_id then
            return win
          end
        end
      end
    end
  end
  for _, win in ipairs(windows) do
    if win.window_id == view.active_window_id then
      return win
    end
  end
end

-- prefix x: close the focused pane, or its tab when it is the last pane, or
-- the session when it is the last tab.
rex.action({
  name = "close_pane",
  title = "Close Pane (or Tab / Session)",
  category = CATEGORY,
  run = function(ctx)
    local view, err = rex.session.view({})
    if err ~= nil then
      error(err, 0)
    end
    local windows = view.windows or {}
    local win = window_for_block(view, ctx.block_id)
    local blocks = 0
    if win ~= nil then
      for _, layer in ipairs(win.layers or {}) do
        blocks = blocks + #(layer.blocks or {})
      end
    end
    if blocks > 1 then
      rex.client.queue("pane.close")
    elseif #windows > 1 then
      rex.client.queue("client.tab.close")
    else
      rex.client.queue("session.close")
    end
  end,
})

-- Sessions -------------------------------------------------------------------

-- prefix 0-5: jump to a session by label.
rex.action({
  name = "goto_session",
  title = "Go to Session by Name",
  category = CATEGORY,
  args = { label = "string" },
  run = function(ctx, args)
    local id, server = h.session_by_label(ctx, args.label)
    if id == nil then
      error("no session named " .. args.label, 0)
    end
    h.select_session(ctx, id, server)
  end,
})

-- C-`: back to the last session. Steps back through
-- focus history to the latest block outside this session, then shows it.
rex.action({
  name = "last_session",
  title = "Last Session",
  category = CATEGORY,
  run = function(ctx)
    local r, err = rex.call("focus_history.reverse", { not_session_id = ctx.session_id })
    if err ~= nil then
      error(err, 0)
    end
    if r.reversed then
      h.select_session(ctx, r.session_id, ctx.server)
    end
  end,
})

-- M-`: hop to the session last left through a hop, on the other host. Each
-- hop stores the session it leaves (server, id) in a file, so the next hop
-- swaps back. Before the first hop there is nothing stored: the host switcher
-- opens instead.
local HOP_FILE = (os.getenv("TMPDIR") or "/tmp") .. "/rex-host-hop"

-- The server (nil for this one) and session ID the last hop left, or nil.
-- The file holds one line: SERVER, a tab, SESSION_ID; SERVER is empty for
-- this server.
local function read_hop()
  local f = io.open(HOP_FILE, "r")
  if not f then
    return nil
  end
  -- everything up to the first tab, then the rest of the line
  local server, id = (f:read("*l") or ""):match("^([^\t]*)\t(.+)$")
  f:close()
  if id then
    return server ~= "" and server or nil, id
  end
end

-- Stores where this hop leaves from, then shows the session the last hop
-- left, or opens the host switcher when there is none on another host.
rex.action({
  name = "host_hop",
  title = "Hop to Last Host",
  category = CATEGORY,
  run = function(ctx)
    local server, id = read_hop()
    local f = io.open(HOP_FILE, "w")
    if f then
      f:write((ctx.server or "") .. "\t" .. ctx.session_id .. "\n")
      f:close()
    end
    if id == nil or server == ctx.server then
      rex.client.queue("client.host.switch")
      return
    end
    h.select_session(ctx, id, server)
  end,
})

-- The session name for DIR: its last two directories (repo/main for
-- ~/repos/org/repo/main, as worktree_session names worktrees), or the last
-- one for a directory right under /.
local function session_name(dir)
  dir = dir:gsub("/+$", "")
  -- the last two path components, else the last one
  return dir:match("([^/]+/[^/]+)$") or dir:match("([^/]+)$") or dir
end

-- prefix a: pick a zoxide directory and open the session named after it
-- (session_name), creating the session in that directory when there is none.
-- The directories come from the machine of the current session. The picker
-- has a fixed width, so the session name is the title and the full path the
-- subtitle.

rex.action({
  name = "session_from_directory",
  title = "Session from Directory…",
  category = CATEGORY,
  run = function(ctx)
    local out = h.session_exec({ "zoxide", "query", "--list" }) or ""
    local home = h.block_info(ctx).home or os.getenv("HOME") or ""
    local items = {}
    for dir in out:gmatch("[^\n]+") do
      if #items >= 2000 then
        break -- rex.ui.pick's limit
      end
      -- the path with the home directory as ~
      local short = dir
      if home ~= "" and dir:sub(1, #home) == home then
        short = "~" .. dir:sub(#home + 1)
      end
      table.insert(items, { id = dir, title = session_name(dir), subtitle = short, icon = "folder" })
    end
    local dir = rex.ui.pick({ title = "Session from directory", placeholder = "directory", items = items })
    if dir == nil then
      return
    end
    local label = session_name(dir)
    local id, server = h.session_by_label(ctx, label)
    if id == nil then
      server = ctx.server
      local r, err = rex.call("session.create", {
        label = label,
        initial_windows = {
          { layout = rex.layout.block({ flavor = h.SHELL, options = { cwd = dir } }) },
        },
      })
      if err ~= nil then
        error(err, 0)
      end
      id = r.session_id
    end
    h.select_session(ctx, id, server)
  end,
})

-- prefix C-x: kill the session after a confirmation. undoable: the app can
-- bring the session back for about a minute (session.undo_close).
rex.action({
  name = "kill_session_confirm",
  title = "Kill Session…",
  category = CATEGORY,
  run = function(ctx)
    local view = rex.session.view({}) or {}
    local answer = rex.ui.pick({
      title = "Kill session " .. (view.label or "") .. "?",
      items = { { id = "no", title = "No" }, { id = "yes", title = "Yes, kill it" } },
    })
    if answer == "yes" then
      local _, err = rex.call("session.destroy", { session_id = ctx.session_id, undoable = true })
      if err ~= nil then
        error(err, 0)
      end
    end
  end,
})

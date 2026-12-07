-- Custom actions: the tmux commands that Rex has no single built-in action
-- for. keys.lua binds them; each also shows up in the command palette
-- (category "Custom") and runs from the CLI with `rex do NAME key=value`.

local h = require("helpers")

local CATEGORY = "Custom"

-- Popups ---------------------------------------------------------------------

-- tmux display-popup. The bindings pass fixed arguments; nvim calls it from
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
-- was focused when the key was pressed (tmux passed #{pane_id}).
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

-- prefix T: tuicr beside the pane, zoomed (split-window ... \; resize-pane -Z).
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

rex.action({
  name = "new_window",
  title = "New Tab in Current Directory",
  category = CATEGORY,
  args = { label = "string?", cmd = "string?" },
  run = function(ctx, args)
    h.new_window(ctx, args.label, args.cmd)
  end,
})

-- tmux send-keys 'TEXT' Enter. For functions that set variables in the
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

-- prefix @ (clear-history).
rex.action({
  name = "clear_history",
  title = "Clear Scrollback",
  category = CATEGORY,
  run = function(ctx)
    rex.block.call(h.TERMINAL, "clear", { block_id = ctx.block_id })
  end,
})

-- prefix H/J/K/L. tmux's `bind -r` repeats for 500ms; Rex has no repeat
-- time, so the first press resizes and enters the exclusive `resize` mode,
-- where H/J/K/L keep resizing until Escape or Enter (keys.lua).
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

-- Sessions -------------------------------------------------------------------

-- prefix 0-5: jump to a session by label (switch-client -t NAME).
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

-- prefix a: pick a zoxide directory and open the session named after its last
-- two directories (audi-genius/main, as sesh names worktrees), creating the
-- session in that directory when there is none. The directories come from the
-- machine of the current session. The picker has a fixed width, so the
-- session name is the title and the full path the subtitle.
local function session_name(dir)
  dir = dir:gsub("/+$", "")
  return dir:match("([^/]+/[^/]+)$") or dir:match("([^/]+)$") or dir
end

rex.action({
  name = "session_from_directory",
  title = "Session from Directory…",
  category = CATEGORY,
  run = function(ctx)
    local out = h.session_sh(ctx, "zoxide query --list") or ""
    local home = h.block_info(ctx).home or os.getenv("HOME") or ""
    local items = {}
    for dir in out:gmatch("[^\n]+") do
      if #items >= 2000 then
        break -- rex.ui.pick's limit
      end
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

-- Internal: a command on this server's machine, for helpers.session_sh in the
-- Mac app's actions on devbox sessions. Short timeout: the app relays the call
-- for 10 seconds.
rex.action({
  name = "sh",
  title = "Run a Command on This Server (internal)",
  category = CATEGORY,
  args = { cmd = "string" },
  run = function(_, args)
    return { stdout = h.sh(args.cmd, { timeout = 8 }) }
  end,
})

-- prefix C-x: confirm-before kill-session. undoable: the app can bring the
-- session back for about a minute (session.undo_close).
rex.action({
  name = "kill_session_confirm",
  title = "Kill Session…",
  category = CATEGORY,
  run = function(ctx)
    local view = rex.session.view({}) or {}
    local answer = rex.ui.pick({
      title = "kill-session " .. (view.label or "") .. "?",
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

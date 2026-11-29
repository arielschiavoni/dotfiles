-- Key bindings: tmux.conf (config/tmux/.config/tmux/tmux.conf) key for key,
-- in the same order and sections, so muscle memory carries over.
--
-- How tmux concepts map:
--   prefix C-a + key      sequence "ctrl+a>KEY"
--   key table (-T git)    longer sequence "ctrl+a>g>w"; Escape cancels any
--                         sequence, like `bind -T git Escape`
--   bind -n KEY           plain binding "KEY"
--   bind -r KEY           enters the exclusive `resize` mode (see bottom)
--   display-popup         floating layer (actions.lua `popup`)
--   window / pane         tab / pane (block)
--
-- Rex reads keys unshifted: | is shift+\, & shift+7, ! shift+1, @ shift+2.

local h = require("helpers")

local PREFIX = "ctrl+a"

-- Bind "ctrl+a>KEY".
local function prefix(key, action, args)
  rex.bind(PREFIX .. ">" .. key, action, args)
end

-- Popup arguments in tmux's terms: w/h fractions, here = '#{pane_current_path}'.
local function popup(key, cmd, w, hh, opts)
  local args = { cmd = cmd, w = w, h = hh, here = true }
  for k, v in pairs(opts or {}) do
    args[k] = v
  end
  prefix(key, "popup", args)
end

-- Prefix ---------------------------------------------------------------------

-- C-a C-a sends C-a to the program (send-prefix)
prefix("ctrl+a", "pane.send_key", { key = "ctrl+a" })

-- r: reload the config (source-file). The server reads init.lua on this
-- machine; `rex config reload` does the same from a shell.
prefix("r", "client.config.reload")

-- Panes ----------------------------------------------------------------------

-- h/j/k/l: select-pane
prefix("h", "pane.focus.left")
prefix("j", "pane.focus.down")
prefix("k", "pane.focus.up")
prefix("l", "pane.focus.right")

-- H/J/K/L: resize-pane by 5, repeatable (see the resize mode below)
prefix("shift+h", "resize_repeat", { direction = "left" })
prefix("shift+j", "resize_repeat", { direction = "down" })
prefix("shift+k", "resize_repeat", { direction = "up" })
prefix("shift+l", "resize_repeat", { direction = "right" })

-- vim-tmux-navigator: C-h/j/k/l move between panes, except in vim and fzf,
-- which get the key (nvim moves to the next Rex pane at its own edge, see
-- nvim/lua/plugins/vim-tmux-navigator.lua). Popups keep the key too, as in
-- tmux. The tmux plugin matches the same programs with its is_vim regex.
local VIM_LIKE = { nvim = true, vim = true, view = true, vimdiff = true, fzf = true }

local function navigate(direction)
  return function(ctx)
    local name = h.foreground_name(ctx.block_id)
    if (name and VIM_LIKE[name]) or h.in_floating_layer(ctx.block_id) then
      return false -- not handled: the key goes to the program
    end
    rex.session.focus_direction({ direction = direction })
    return true
  end
end

rex.bind("ctrl+h", navigate("left"))
rex.bind("ctrl+j", navigate("down"))
rex.bind("ctrl+k", navigate("up"))
rex.bind("ctrl+l", navigate("right"))

-- Sessions -------------------------------------------------------------------

-- C-`: last session (actions.lua)
rex.bind("ctrl+`", "last_session")
-- C-S-j / C-S-k: previous / next session (switch-client -p / -n)
rex.bind("ctrl+shift+j", "session.previous")
rex.bind("ctrl+shift+k", "session.next")

-- M-`: the devbox hop. Rex reaches the devbox as a remote host in the same
-- app, so there is nothing to detach: switch hosts instead.
rex.bind("alt+`", "client.host.switch")

-- 0-5: direct access to sessions
prefix("0", "goto_session", { label = "base" })
prefix("1", "goto_session", { label = "notes" })
prefix("2", "goto_session", { label = "falcon-renderer/main" })
prefix("3", "goto_session", { label = "site-search/main" })
prefix("4", "goto_session", { label = "audi-genius/main" })
prefix("5", "goto_session", { label = "fa-genius/main" })

-- git table (prefix g) ---------------------------------------------------------
--
-- The fish functions detect Rex (REX_BLOCK set, TMUX unset) and create and
-- switch sessions with the rex CLI (functions/_rex_*.fish). hold = tmux -EE:
-- the popup closes on success and stays open on failure.
popup("g>w", "fworktree", 0.55, 0.3, { hold = true, label = "fworktree" })
popup("g>c", "fclone", 0.55, 0.3, { hold = true, label = "fclone" })
popup("g>shift+c", "fclone_url", 0.55, 0.15, { hold = true, label = " Clone repo from URL " })
popup("g>d", "gh dash", 1, 1, { label = "gh dash" })
popup("g>x", "git_pr_cleanup", 0.55, 0.3, { label = "git_pr_cleanup" })
popup("g>shift+x", "git_pr_cleanup --force", 0.55, 0.3, { label = "git_pr_cleanup --force" })
-- typed into the pane: GITHUB_TOKEN must land in the calling shell
prefix("g>t", "send_line", { text = "github_token_pick" })

-- aws table (prefix A) -------------------------------------------------------

prefix("shift+a>l", "send_line", { text = "aws_login" })
prefix("shift+a>shift+l", "send_line", { text = "aws_login --all" })
prefix("shift+a>e", "send_line", { text = "aws configure list" })

-- M: leaf markdown preview of the pane's directory
popup("shift+m", "leaf", 1, 1)

-- agent table (prefix o) -----------------------------------------------------

prefix("o>o", "split", { direction = "right", cmd = "opencode" })
prefix("o>p", "split", { direction = "right", cmd = "pi" })
-- pi sandboxed (bubblewrap): keep the pane open if pi-safe refuses the dir
prefix("o>s", "split", {
  direction = "right",
  cmd = "pi-safe; or read -n1 -P '[pi-safe failed - press a key]'",
})
prefix("o>t", "split", { direction = "right", cmd = "pi_translate" })
-- @mentions typed into the focused pane: f = files from the Mac, r = a file
-- from another repo
prefix("o>f", "agent_mention", { mode = "share" })
prefix("o>r", "agent_mention", { mode = "repos" })
-- b = the bork CLI build pi runs; l = link capability skills into the project
popup("o>b", "bork_use", 0.55, 0.3, { hold = true })
popup("o>l", "skill_link", 0.7, 0.6, { hold = true })

-- Tools ----------------------------------------------------------------------

-- .: lazygit in a full-screen popup
popup(".", "lazygit", 1, 1, { label = "lazygit" })
-- ,: hunk diff in a dedicated tab
prefix(",", "new_window", { label = "hunk", cmd = "hunk diff" })
-- T: tuicr working-tree review, split and zoomed
prefix("shift+t", "split_zoomed", { cmd = "tuicr -w" })
-- R: rename the tab (rename-window)
prefix("shift+r", "client.tab.rename")

-- p: gopass; e: environment variables
popup("p", "find_password", 0.9, 0.9)
popup("e", "env | fzf", 0.9, 0.9, { here = false })

-- Tabs (tmux windows) --------------------------------------------------------

rex.bind("ctrl+[", "client.tab.previous")
rex.bind("ctrl+]", "client.tab.next")

-- c: new tab; -: split below; |: split right. All in the pane's directory.
prefix("c", "new_window")
prefix("-", "split", { direction = "down" })
prefix("shift+\\", "split", { direction = "right" })

-- Closing, no confirmation
prefix("shift+7", "client.tab.close") -- & kill-window
prefix("x", "pane.close") -- kill-pane
prefix("shift+x", "pane.close_others") -- kill-pane -a
prefix("shift+1", "pane.move_to_new_tab") -- ! break-pane
prefix("ctrl+x", "kill_session_confirm") -- confirm-before kill-session
prefix("shift+2", "clear_history") -- @ clear-history

-- q: toggle the status bar; Rex's counterpart is the sidebar
prefix("q", "client.sidebar.toggle")

-- s: switch session, with Rex's built-in session switcher
prefix("s", "session.switch")
-- a: session from a zoxide directory (actions.lua)
prefix("a", "session_from_directory")

-- tmux defaults that tmux.conf keeps --------------------------------------

prefix("z", "pane.zoom") -- resize-pane -Z
-- copy mode: Rex's is vi-style already (v, V, C-v, y, Enter), like
-- `mode-keys vi` and the copy-mode-vi bindings
prefix("[", "pane.copy_mode.enter")
prefix("n", "client.tab.next") -- (p stays gopass, as in tmux.conf)
prefix("w", "pane.go_to") -- choose-tree
prefix("shift+4", "session.rename") -- $ rename-session
prefix("shift+;", "client.palette.toggle") -- : command-prompt

-- tmux-thumbs (thumbs/) ---------------------------------------------------
--
-- prefix Space: a hint on each URL, path, hash, ... on screen. A hint copies
-- its text; Shift and the hint also opens it (@thumbs-upcase-command).
require("thumbs").setup({
  key = PREFIX .. ">space",
  category = "Custom",
  patterns = require("thumbs.patterns"), -- the @thumbs-regexp-N
})

-- resize mode ----------------------------------------------------------------
--
-- Entered by prefix H/J/K/L after the first step. Exclusive, so stray keys
-- do not reach the terminal; Escape or Enter leaves.
rex.mode("resize", { exclusive = true })
for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.bind("resize/shift+" .. key, "pane.resize", { direction = direction, amount = 5 })
  rex.bind("resize/" .. key, "pane.resize", { direction = direction, amount = 5 })
end
rex.bind("resize/enter", "client.mode.exit")

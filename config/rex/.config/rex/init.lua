-- Rex server config, shared by the Mac and devbox servers. Each server reads
-- its own machine's copy. Apply edits with `rex config reload` on that machine, check them with
-- `rex config check`. Reference: https://www.superlogical.com/rex/docs/reference/lua
--
-- Split into:
--   helpers.lua  popups, splits and tabs in the pane's directory, typing
--                into a pane
--   actions.lua  custom actions for what Rex has no built-in action for
--                (palette category "Custom")
--   git.lua      git actions: worktree and clone sessions, PR cleanup
--   keys.lua     the bindings
--
-- The fish functions behind some popups (fclone, gh_pr_review, ...) drive
-- sessions with the rex CLI; see config/rex/README.md.

require("actions")
require("git")
require("keys")

-- Repeat mode ----------------------------------------------------------------
-- A second way into repeatable resize (keys.lua's resize mode is the first):
-- ctrl+a ctrl+r, then H/J/K/L.
rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+a>ctrl+r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")
rex.bind("repeat/shift+h", "pane.resize", { amount = 5, direction = "left" })
rex.bind("repeat/shift+j", "pane.resize", { amount = 5, direction = "down" })
rex.bind("repeat/shift+k", "pane.resize", { amount = 5, direction = "up" })
rex.bind("repeat/shift+l", "pane.resize", { amount = 5, direction = "right" })

-- As in Ghostty (~/.config/ghostty/config) -----------------------------------
rex.bind("cmd+r", "client.config.reload")

-- cmd+k clears the terminal, as in Ghostty; the session picker moves to
-- shift+cmd+k.
rex.bind("cmd+k", "com.superlogical.terminal.clear")
rex.bind("shift+cmd+k", "session.switch")

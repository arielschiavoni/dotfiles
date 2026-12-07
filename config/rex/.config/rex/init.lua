-- Rex server config, shared by the Mac and devbox servers. Each server reads
-- its own machine's copy. Apply edits with `rex config reload` on that machine, check them with
-- `rex config check`. Reference: https://www.superlogical.com/rex/docs/reference/lua
--
-- The setup mirrors tmux.conf, with the same keys, so either multiplexer can
-- be used while moving over:
--   helpers.lua  Lua counterparts of tmux's building blocks (popups, splits
--                in the pane's directory, send-keys)
--   actions.lua  custom actions for what Rex has no built-in action for
--                (palette category "Custom")
--   keys.lua     the bindings, in tmux.conf's order
--
-- The fish functions behind the popups (fworktree, fclone, git_pr_cleanup,
-- gh_pr_review, ...) detect Rex and use the rex CLI in place of tmux; see
-- config/rex/README.md.

require("actions")
require("keys")

-- Migrated from tmux (~/.config/tmux/tmux.conf + tokyonight.conf) -------------
-- keys.lua already binds every tmux key; these are the translated lines whose
-- keys it leaves free. The repeat mode is a second way into repeatable resize
-- (keys.lua's resize mode is the first): ctrl+a ctrl+r, then H/J/K/L.
rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+a>ctrl+r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")
rex.bind("repeat/shift+h", "pane.resize", { amount = 5, direction = "left" })
rex.bind("repeat/shift+j", "pane.resize", { amount = 5, direction = "down" })
rex.bind("repeat/shift+k", "pane.resize", { amount = 5, direction = "up" })
rex.bind("repeat/shift+l", "pane.resize", { amount = 5, direction = "right" })

-- Migrated from Ghostty (~/.config/ghostty/config) ----------------------------
rex.bind("cmd+r", "client.config.reload")

-- cmd+k clears the terminal, as in Ghostty; the session picker moves to
-- shift+cmd+k.
rex.bind("cmd+k", "com.superlogical.terminal.clear")
rex.bind("shift+cmd+k", "session.switch")

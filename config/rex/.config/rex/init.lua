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

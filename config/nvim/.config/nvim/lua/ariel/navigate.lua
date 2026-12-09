-- C-h/j/k/l move between nvim windows and Rex panes as one grid. Rex passes
-- the keys to nvim (config/rex/.config/rex/keys.lua); at its edge nvim asks
-- Rex to move on with `rex focus`. Outside Rex they only move between nvim
-- windows.
local in_rex = vim.env.REX_BLOCK ~= nil

local function navigate(wincmd, direction)
  return function()
    local win = vim.api.nvim_get_current_win()
    vim.cmd.wincmd(wincmd)
    if in_rex and direction and vim.api.nvim_get_current_win() == win then
      vim.system({ "rex", "focus", direction })
    end
  end
end

vim.keymap.set("n", "<c-h>", navigate("h", "left"), { desc = "Window or Rex pane left" })
vim.keymap.set("n", "<c-j>", navigate("j", "down"), { desc = "Window or Rex pane down" })
vim.keymap.set("n", "<c-k>", navigate("k", "up"), { desc = "Window or Rex pane up" })
vim.keymap.set("n", "<c-l>", navigate("l", "right"), { desc = "Window or Rex pane right" })
-- previous window: nvim only, Rex has no "last pane"
vim.keymap.set("n", "<c-\\>", navigate("p", nil), { desc = "Previous window" })

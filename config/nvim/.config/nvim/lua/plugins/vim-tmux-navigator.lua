-- C-h/j/k/l move between nvim windows and multiplexer panes as one grid.
-- In tmux the plugin does it. In Rex, Rex's C-h/j/k/l pass the key to nvim
-- (config/rex/.config/rex/keys.lua), and at its edge nvim asks Rex to move on
-- with `rex focus`.
local in_rex = vim.env.TMUX == nil and vim.env.REX_BLOCK ~= nil

local function rex_navigate(wincmd, direction)
  local win = vim.api.nvim_get_current_win()
  vim.cmd("wincmd " .. wincmd)
  if direction and vim.api.nvim_get_current_win() == win then
    vim.system({ "rex", "focus", direction })
  end
end

local function navigate(tmux_cmd, wincmd, direction)
  return function()
    if in_rex then
      rex_navigate(wincmd, direction)
    else
      vim.cmd(tmux_cmd)
    end
  end
end

return {
  "christoomey/vim-tmux-navigator",
  -- The plugin's own C-h/j/k/l maps replace the ones below once lazy.nvim
  -- loads it, and they only move between nvim windows outside tmux.
  init = function()
    vim.g.tmux_navigator_no_mappings = 1
  end,
  cmd = {
    "TmuxNavigateLeft",
    "TmuxNavigateDown",
    "TmuxNavigateUp",
    "TmuxNavigateRight",
    "TmuxNavigatePrevious",
    "TmuxNavigatorProcessList",
  },
  keys = {
    { "<c-h>", navigate("TmuxNavigateLeft", "h", "left") },
    { "<c-j>", navigate("TmuxNavigateDown", "j", "down") },
    { "<c-k>", navigate("TmuxNavigateUp", "k", "up") },
    { "<c-l>", navigate("TmuxNavigateRight", "l", "right") },
    -- previous window: nvim only in Rex, which has no "last pane"
    { "<c-\\>", navigate("TmuxNavigatePrevious", "p", nil) },
  },
}

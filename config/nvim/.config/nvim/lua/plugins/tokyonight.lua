-- The pi theme (pi/.pi/agent/themes/tokyonight_night.json) is this plugin's
-- extras/pi/tokyonight_night.json (https://github.com/folke/tokyonight.nvim/blob/main/extras/pi/tokyonight_night.json) with the thinking-level borders changed to a gray-to-red ramp.
return {
  "folke/tokyonight.nvim",
  lazy = false,
  priority = 1000,
  config = function()
    require("tokyonight").setup({
      style = "night",
      lualine_bold = true,
    })
  end,
}

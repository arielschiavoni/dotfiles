-- Preview the current buffer with leaf in a full-screen tmux popup, or a
-- full-screen floating pane in Rex (the `popup` action in
-- config/rex/.config/rex/actions.lua).
local function leaf_popup()
  local in_tmux = vim.env.TMUX ~= nil
  local in_rex = not in_tmux and vim.env.REX_BLOCK ~= nil
  if not in_tmux and not in_rex then
    vim.notify("leaf preview needs tmux or Rex", vim.log.levels.WARN)
    return
  end
  if vim.bo.filetype ~= "markdown" then
    vim.notify("leaf preview is for markdown files", vim.log.levels.WARN)
    return
  end
  local file = vim.api.nvim_buf_get_name(0)
  if file == "" then
    vim.notify("Save the buffer before previewing", vim.log.levels.WARN)
    return
  end
  local dir = vim.fn.fnamemodify(file, ":h")
  local cmd = "leaf " .. vim.fn.shellescape(file)
  if in_rex then
    vim.fn.jobstart({ "rex", "do", "popup", "cmd=" .. cmd, "cwd=" .. dir, "w=1", "h=1" })
    return
  end
  vim.fn.jobstart({
    "tmux",
    "popup",
    "-d",
    dir,
    "-w100%",
    "-h100%",
    "-E",
    cmd,
  })
end

vim.keymap.set("n", "<leader>mp", leaf_popup, { desc = "Preview file with leaf (popup)" })

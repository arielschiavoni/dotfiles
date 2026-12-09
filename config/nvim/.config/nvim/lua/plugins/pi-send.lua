-- Send neovim context to a pi agent running in a Rex pane. pi-send.nvim
-- renders the context; lua/ariel/pi_send_rex.lua finds the pi panes and
-- pastes into them.
-- Pastes into pi's prompt without submitting (send.append_newline = false),
-- so the message can still be reviewed and edited before hitting enter.
local rex = require("ariel.pi_send_rex")

-- Paste into the pane, then focus it (pi-send has no option for this).
local function deliver(pane, text)
  local ok, err = pcall(rex.send, pane, text)
  if not ok then
    vim.notify(tostring(err), vim.log.levels.ERROR)
    return
  end
  rex.focus(pane)
end

-- pick: always show the pane picker instead of matching on cwd.
local function send(msg, pick)
  local ps = require("pi_send")

  local text = ps.render({ msg = msg })

  -- render() re-selects the visual range with `gv`. Leave visual mode.
  if vim.fn.mode():match("^[vV\22]") then
    vim.api.nvim_feedkeys(vim.keycode("<Esc>"), "nx", false)
  end

  if not text then
    vim.notify("Nothing to send to pi", vim.log.levels.WARN)
    return
  end

  -- The plugin itself does not match on directory: with a single pi pane it
  -- sends there unconditionally, even when it belongs to another project.
  -- Prefer a pane whose cwd contains ours, and fall back to the picker.
  if not pick then
    local ok, panes = pcall(rex.panes)
    if ok then
      local cwd = vim.uv.cwd()
      local matches = vim.tbl_filter(function(pane)
        return pane.cwd ~= "" and vim.startswith(cwd, pane.cwd)
      end, panes)

      if #matches == 1 then
        deliver(matches[1], text)
        return
      end
    end
  end

  rex.choose(function(pane)
    if pane then
      deliver(pane, text)
    end
  end)
end

return {
  "SavingFrame/pi-send.nvim",
  main = "pi_send",
  opts = {
    send = {
      -- Do not append a trailing newline: the paste stays in pi's prompt
      -- instead of submitting the turn.
      append_newline = false,
    },
  },
  -- stylua: ignore start
  keys = {
    { "<leader>ia", function() send("{this}") end,      mode = { "n", "x" }, desc = "Append context to pi" },
    { "<leader>is", function() send("{selection}") end, mode = "x",          desc = "Append selection to pi" },
    { "<leader>if", function() send("{file}") end,                           desc = "Append file to pi" },
    { "<leader>il", function() send("{line}") end,                           desc = "Append line to pi" },
    { "<leader>ip", function() send("{this}", true) end, mode = { "n", "x" }, desc = "Append context to pi (pick pane)" },
  },
  -- stylua: ignore end
}

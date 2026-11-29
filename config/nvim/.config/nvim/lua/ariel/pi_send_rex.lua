-- Rex backend for pi-send.nvim, which only knows tmux panes
-- (lua/plugins/pi-send.lua picks it in Rex). Panes have the fields the tmux
-- backend returns, so the rest of pi-send.lua works on both.
local M = {}

-- Lists the pi blocks in this terminal's session. pi shows as argv0 "pi"
-- (node sets its title); pi-safe as "pi-safe".
local LIST = [[
local panes = {}
local view = rex.session.view({}) or {}
for index, win in ipairs(view.windows or {}) do
  for _, layer in ipairs(win.layers or {}) do
    for _, b in ipairs(layer.blocks or {}) do
      local p = rex.block.call("com.superlogical.terminal", "process", { block_id = b.block_id })
      local fg = p and p.foreground or {}
      local name = (fg.argv0 or ""):match("[^/]+$")
      if name == "pi" or name == "pi-safe" then
        table.insert(panes, {
          id = b.block_id,
          session_id = view.session_id,
          session = view.label,
          window_index = index,
          window = win.label,
          title = b.label or "",
          command = name,
          cwd = fg.cwd or "",
        })
      end
    end
  end
end
return { panes = panes }
]]

-- A paste event, so pi gets a bracketed paste, as tmux paste-buffer gives.
local PASTE = [[
local _, err = rex.call("block.event", {
  session_id = rex.args.session_id,
  block_id = rex.args.block_id,
  event = { type = "paste", payload = { text = rex.args.text } },
})
if err ~= nil then error(err, 0) end
]]

local function run(cmd, opts)
  local obj = vim.system(cmd, opts or {}):wait()
  if obj.code ~= 0 then
    error(vim.trim(obj.stderr or "") ~= "" and vim.trim(obj.stderr) or "rex failed")
  end
  return obj.stdout or ""
end

function M.panes()
  return vim.json.decode(run({ "rex", "do", "-e", LIST, "--json" })).panes or {}
end

function M.send(pane, text)
  local args = vim.json.encode({ session_id = pane.session_id, block_id = pane.id, text = text })
  run({ "rex", "do", "-e", PASTE, "--args", "-" }, { stdin = args })
end

function M.focus(pane)
  run({ "rex", "focus", pane.id })
end

-- pi-send's picker lists tmux panes, so this mirrors it for Rex.
function M.choose(cb)
  local ok, panes = pcall(M.panes)
  if not ok then
    vim.notify(tostring(panes), vim.log.levels.ERROR)
    return
  end
  if #panes == 0 then
    vim.notify("No Rex panes with pi found", vim.log.levels.WARN)
    return
  end
  if #panes == 1 then
    cb(panes[1])
    return
  end
  vim.ui.select(panes, {
    prompt = "Select pi pane:",
    format_item = function(pane)
      return string.format("[%s] %s", pane.window, pane.title ~= "" and pane.title or pane.command)
    end,
  }, cb)
end

return M

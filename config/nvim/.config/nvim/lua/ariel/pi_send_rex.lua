-- Rex backend for pi-send.nvim, which only knows tmux panes
-- (lua/plugins/pi-send.lua picks it in Rex). Panes have the fields the tmux
-- backend returns, so the rest of pi-send.lua works on both.
local M = {}

-- Lists the terminal blocks in this terminal's session with the process Rex
-- reports for each. That is the foreground process group's leader, which is
-- often not pi itself: `fish -c` (Rex popups and keys) runs pi without job
-- control, so the leader is fish, and pi-safe execs pasta, which starts bwrap
-- and pi in namespaces. M.panes looks for pi below it in the process tree.
local LIST = [[
local blocks = {}
local view = rex.session.view({}) or {}
for index, win in ipairs(view.windows or {}) do
  for _, layer in ipairs(win.layers or {}) do
    for _, b in ipairs(layer.blocks or {}) do
      local p = rex.block.call("com.superlogical.terminal", "process", { block_id = b.block_id })
      local fg = p and (p.foreground or p.child)
      if fg and fg.pid then
        table.insert(blocks, {
          id = b.block_id,
          session_id = view.session_id,
          session = view.label,
          window_index = index,
          window = win.label,
          title = b.label or "",
          pid = fg.pid,
          cwd = fg.cwd or "",
        })
      end
    end
  end
end
return { blocks = blocks }
]]

local PI = { pi = true, ["pi-safe"] = true }

-- Children and program name (argv0's basename; node sets pi's to "pi") of
-- every process on this machine.
local function process_table()
  local children, names = {}, {}
  local out = vim.system({ "ps", "-eo", "pid=,ppid=,args=" }):wait().stdout or ""
  for line in out:gmatch("[^\n]+") do
    local pid, ppid, args = line:match("^%s*(%d+)%s+(%d+)%s+(.*)$")
    if pid then
      pid, ppid = tonumber(pid), tonumber(ppid)
      names[pid] = (args:match("^(%S+)") or ""):match("([^/]+)$")
      children[ppid] = children[ppid] or {}
      table.insert(children[ppid], pid)
    end
  end
  return children, names
end

-- The name of the first pi process at or below PID, or nil.
local function find_pi(pid, children, names)
  if PI[names[pid]] then
    return names[pid]
  end
  for _, child in ipairs(children[pid] or {}) do
    local name = find_pi(child, children, names)
    if name then
      return name
    end
  end
end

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
  local blocks = vim.json.decode(run({ "rex", "do", "-e", LIST, "--json" })).blocks or {}
  local children, names = process_table()
  local panes = {}
  for _, block in ipairs(blocks) do
    block.command = find_pi(block.pid, children, names)
    if block.command then
      table.insert(panes, block)
    end
  end
  return panes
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

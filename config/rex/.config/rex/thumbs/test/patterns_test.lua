-- Tests for patterns.lua, with the built-in patterns behind them as in use:
--   rex do thumbs/test/patterns_test.lua
local here = debug.getinfo(1, "S").source:gsub("^@", "")
local root = here:match("^(.*)/test/[^/]*$") or "."
local M = dofile(root .. "/matcher.lua")
local patterns = M.compile(dofile(root .. "/patterns.lua"))

local failed, passed = 0, 0

local function texts(line)
  local out = {}
  for _, m in ipairs(M.find(line, patterns)) do
    out[#out + 1] = line:sub(m[1], m[2])
  end
  return table.concat(out, " | ")
end

local function eq(name, got, want)
  if got == want then
    passed = passed + 1
  else
    failed = failed + 1
    print(("FAIL %s\n  got:  %s\n  want: %s"):format(name, got, want))
  end
end

local jwt = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0In0.dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
eq("JWT", texts("Authorization: Bearer " .. jwt), jwt)
eq("JWT in quotes", texts('token="' .. jwt .. '"'), jwt)
eq("p-e ID", texts("id p123456-e1234567 ok"), "p123456-e1234567")
eq("p-e ID, 5 and 8 digits", texts("p12345-e12345678"), "p12345-e12345678")
eq("p-e ID, too few digits", texts("p1234-e12345"), "")
eq("p-e ID, too many digits", texts("p123456789-e12345"), "")
-- e123456 alone still looks like a git hash to the built-ins
eq("p-e ID inside a word", texts("xp123456-e123456"), "e123456")

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
  rex.stop(1)
end

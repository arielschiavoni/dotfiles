-- Aurora DSQL has no static password: the "password" is an IAM token that
-- expires. The connection URL is built lazily from $DSQL_HOST (and optionally
-- $DSQL_USER, default "admin") using the AWS profile of the current shell.
local TOKEN_TTL_SECONDS = 10 * 60

local cache = {}

local function dsql_url()
  local host = vim.env.DSQL_HOST
  if not host or host == "" then
    error("DSQL_HOST is not set (<cluster-id>.dsql.<region>.on.aws)")
  end

  local cached = cache[host]
  if cached and os.time() - cached.at < TOKEN_TTL_SECONDS then
    return cached.url
  end

  local region = host:match("%.dsql%.([^.]+)%.on%.aws$")
  local user = vim.env.DSQL_USER or "admin"
  local subcommand = user == "admin" and "generate-db-connect-admin-auth-token" or "generate-db-connect-auth-token"

  local result = vim
    .system({
      "aws",
      "dsql",
      subcommand,
      "--hostname",
      host,
      "--region",
      region,
    }, { text = true })
    :wait()
  if result.code ~= 0 then
    error("aws dsql token failed: " .. (result.stderr or ""))
  end

  local token = vim.trim(result.stdout):gsub("[^%w%-_%.~]", function(c)
    return string.format("%%%02X", c:byte())
  end)
  local url = string.format("postgresql://%s:%s@%s:5432/postgres?sslmode=require", user, token, host)
  cache[host] = { url = url, at = os.time() }
  return url
end

return {
  "kristijanhusak/vim-dadbod-ui",
  dependencies = {
    { "tpope/vim-dadbod", lazy = true },
  },
  cmd = { "DBUI", "DBUIToggle", "DBUIAddConnection", "DBUIFindBuffer" },
  keys = {
    { "<leader>Q", "<cmd>DBUIToggle<cr>", desc = "Database UI" },
  },
  init = function()
    vim.g.db_ui_use_nerd_fonts = 1
    vim.g.db_ui_save_location = vim.fn.expand("~/repos/arielschiavoni/sql-queries")
    -- run queries explicitly (<leader>S) instead of on every :w
    vim.g.db_ui_execute_on_save = 0
    vim.g.dbs = { dsql = dsql_url }
  end,
}

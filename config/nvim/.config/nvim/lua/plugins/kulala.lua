return {
  "mistweaverco/kulala.nvim",
  enabled = true,
  ft = { "http", "rest" },
  opts = {
    -- your configuration comes here
    global_keymaps = true,
    -- <c-h>/<c-l> move between windows and Rex panes (lua/ariel/navigate.lua)
    kulala_keymaps = {
      ["Previous tab"] = false,
      ["Next tab"] = false,
    },
    ui = {
      pickers = {
        snacks = {
          layout = {
            preset = "ivy",
          },
        },
      },
      -- 2Mb
      max_response_size = 4000000,
    },
    default_env = "emea_stage",
  },
  config = function(_, opts)
    require("kulala").setup(opts)

    -- kulala-core 3.2.1 does not decompress Content-Encoding: gzip responses,
    -- returning the compressed bytes as binary even for application/json.
    local bridge = require("kulala.cmd.kulala_core_bridge")
    local config = require("kulala.config")

    local function header_value(headers, name)
      if type(headers) ~= "table" then
        return nil
      end
      local target = name:lower()
      for k, v in pairs(headers) do
        if type(k) == "string" and k:lower() == target then
          return tostring(v)
        end
      end
      return nil
    end

    local function decompress_gzip_responses(wrapper)
      if type(wrapper) ~= "table" or type(wrapper.data) ~= "table" then
        return wrapper
      end
      local fmt = config.get().response_format or {}
      for _, item in ipairs(wrapper.data) do
        local body = type(item) == "table" and item.body or nil
        local encoding = header_value(type(item) == "table" and item.headers or nil, "content-encoding")
        if
          type(body) == "table"
          and body.type == "binary"
          and body.encoding == "base64"
          and type(body.content) == "string"
          and encoding
          and vim.trim(encoding):lower() == "gzip"
        then
          local ok, raw = pcall(vim.base64.decode, body.content)
          if ok and type(raw) == "string" then
            local res = vim.system({ "gzip", "-dc" }, { stdin = raw, text = false }):wait()
            if res.code == 0 and type(res.stdout) == "string" then
              local mt = (body.mediaType or ""):lower()
              if mt:find("json", 1, true) then
                local formatted = bridge.format_json(nil, {
                  text = res.stdout,
                  indent = fmt.indent,
                  expand_tabs = fmt.expand_tabs,
                  sort_keys = fmt.sort_keys,
                })
                item.body = {
                  type = "json",
                  mediaType = body.mediaType,
                  formatted = formatted or res.stdout,
                  byteLength = #res.stdout,
                }
              elseif mt:find("^text/") or mt:find("xml", 1, true) or mt:find("javascript", 1, true) then
                item.body = {
                  type = "text",
                  mediaType = body.mediaType,
                  content = res.stdout,
                  byteLength = #res.stdout,
                }
              end
            end
          end
        end
      end
      return wrapper
    end

    local orig_run = bridge.run
    bridge.run = function(payload, cwd)
      local wrapper, err = orig_run(payload, cwd)
      return decompress_gzip_responses(wrapper), err
    end

    local orig_run_async = bridge.run_async
    bridge.run_async = function(payload, cwd, on_done, hooks)
      return orig_run_async(payload, cwd, function(wrapper, err)
        on_done(decompress_gzip_responses(wrapper), err)
      end, hooks)
    end
  end,
}

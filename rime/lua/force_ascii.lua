-- force_ascii.lua
-- Mirrors Squirrel's live ascii_mode ("1" = EN, "0" = CN) to /tmp/rime_ascii_mode
-- so SketchyBar and Neovim always know Squirrel's real Chinese/English state.

local STATE_PATH = "/tmp/rime_ascii_mode"
local last_written = nil

local function write_ascii_state(is_ascii)
  local val = is_ascii and "1" or "0"
  if val == last_written then return end
  local f = io.open(STATE_PATH, "w")
  if f then
    f:write(val)
    f:close()
    last_written = val
  end
end

local M = {}

function M.init(env)
  local ctx = env.engine.context
  write_ascii_state(ctx:get_option("ascii_mode"))
  env.ascii_conn = ctx.option_update_notifier:connect(function(context, name)
    if name == "ascii_mode" then
      write_ascii_state(context:get_option("ascii_mode"))
    end
  end)
end

function M.fini(env)
  if env.ascii_conn then
    env.ascii_conn:disconnect()
    env.ascii_conn = nil
  end
end

function M.func(key, env)
  return 2 -- kNoop (do not intercept any keys)
end

return M

-- force_ascii.lua
-- 1. Intercepts F19 -> unconditionally forces Squirrel into English (ascii_mode = true)
--    without ever switching to macOS ABC (used by Neovim InsertLeave/FocusGained/VimEnter).
-- 2. Intercepts F18 -> toggles Squirrel ascii_mode (used by SketchyBar tray click).
-- 3. Mirrors current ascii_mode ("1" = EN, "0" = CN) to /tmp/rime_ascii_mode so
--    SketchyBar always displays Squirrel's live Chinese/English state.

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
  local repr = key:repr()
  if repr == "F19" then
    local ctx = env.engine.context
    if not ctx:get_option("ascii_mode") then
      ctx:clear()
      ctx:set_option("ascii_mode", true)
    end
    write_ascii_state(true)
    return 1 -- kAccepted (swallow key completely)
  elseif repr == "F18" then
    local ctx = env.engine.context
    local next_ascii = not ctx:get_option("ascii_mode")
    if next_ascii then
      ctx:clear()
    end
    ctx:set_option("ascii_mode", next_ascii)
    write_ascii_state(next_ascii)
    return 1 -- kAccepted
  elseif repr == "Release+F19" or repr == "Release+F18" then
    return 1 -- swallow keyUp as well
  end
  return 2 -- kNoop
end

return M

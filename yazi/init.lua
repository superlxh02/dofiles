-- Yazi init.lua
-- 1. 进入 /Users/lxh 时默认聚焦到 workspace 文件夹
-- 2. 在 / 仅显示 Users、opt 与 usr，在 /usr 仅显示 local（含左侧父目录栏）

local ROOT_ALLOW = { opt = true, usr = true, Users = true }
local USR_ALLOW = { ["local"] = true }

local function apply_dir_rules()
  if not cx or not cx.active then
    return
  end

  local cwd = tostring(cx.active.current.cwd)

  if cwd == "/" then
    ya.emit("filter_do", { "^(opt|usr|Users)$", smart = false })
  elseif cwd == "/usr" then
    ya.emit("filter_do", { "^local$", smart = false })
  else
    ya.emit("filter_do", { "", smart = false })
  end

  if cwd == "/Users/lxh" then
    ya.emit("reveal", { "/Users/lxh/workspace" })
  end
end

ps.sub("cd", apply_dir_rules)
apply_dir_rules()

-- 同步过滤左侧 Parent（父目录）栏在 / 和 /usr 下的显示条目
function Parent:redraw()
  if not self._folder then
    return {}
  end

  local cwd = tostring(self._folder.cwd)
  local allow = nil
  if cwd == "/" then
    allow = ROOT_ALLOW
  elseif cwd == "/usr" then
    allow = USR_ALLOW
  end

  local left, right = {}, {}
  for _, f in ipairs(self._folder.window) do
    if not allow or allow[f.name] then
      local entity = Entity:new(f)
      left[#left + 1], right[#right + 1] = entity:redraw(), Linemode:new(f):redraw()
      local max = math.max(0, self._area.w - right[#right]:width())
      left[#left]:truncate { max = max, ellipsis = entity:ellipsis(max) }
    end
  end

  return {
    ui.List(left):area(self._area),
    ui.Text(right):area(self._area):align(ui.Align.RIGHT),
  }
end

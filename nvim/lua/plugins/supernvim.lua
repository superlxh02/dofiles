-- =============================================================================
-- SUPERNVIM — DeepSeek Abyss Glass Edition UI & Layout Overhaul
--   • Dual-pane cyber dashboard (SUPERNVIM ANSI-Shadow banner + Quick Actions
--     + Recent Files + Projects + Live Workspace/Git badge + Startup stats)
--   • Smooth scroll, animated indent scopes, fancy rounded notifier & picker
--   • Floating rounded capsule statusline matching SketchyBar DeepSeek pills
--   • Modern Helix-style floating Which-Key & polished Neo-tree sidebar
-- =============================================================================

local SUPERNVIM_HEADER = table.concat({
  "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━",
  "███████╗██╗   ██╗██████╗ ███████╗██████╗ ███╗   ██╗██╗   ██╗██╗███╗   ███╗",
  "██╔════╝██║   ██║██╔══██╗██╔════╝██╔══██╗████╗  ██║██║   ██║██║████╗ ████║",
  "███████╗██║   ██║██████╔╝█████╗  ██████╔╝██╔██╗ ██║██║   ██║██║██╔████╔██║",
  "╚════██║██║   ██║██╔═══╝ ██╔══╝  ██╔══██╗██║╚██╗██║╚██╗ ██╔╝██║██║╚██╔╝██║",
  "███████║╚██████╔╝██║     ███████╗██║  ██║██║ ╚████║ ╚████╔╝ ██║██║ ╚═╝ ██║",
  "╚══════╝ ╚═════╝ ╚═╝     ╚══════╝╚═╝  ╚═╝╚═╝  ╚═══╝  ╚═══╝  ╚═╝╚═╝     ╚═╝",
  "             ✦  S U P E R N V I M  ·  A b y s s   G l a s s  ✦            ",
  "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━",
}, "\n")

local function telemetry_bar()
  local cwd = vim.fn.fnamemodify(vim.fn.getcwd(), ":~")
  if #cwd > 28 then cwd = "…" .. cwd:sub(-27) end

  local branch = ""
  local git_head = vim.fn.findfile(".git/HEAD", ".;")
  if git_head ~= "" then
    local ok, lines = pcall(vim.fn.readfile, git_head, "", 1)
    if ok and lines[1] then
      local ref = lines[1]:match "^ref: refs/heads/(.+)$"
      branch = ref or ""
    end
  end

  local v = vim.version()
  local ver = string.format("v%d.%d.%d", v.major, v.minor, v.patch)
  local now = os.date "%H:%M"

  local chunks = {
    { "󰉋 " .. cwd, hl = "SnacksDashboardTitle" },
  }
  if branch ~= "" then
    table.insert(chunks, { "   │   ", hl = "SnacksDashboardDir" })
    table.insert(chunks, { " " .. branch, hl = "SnacksDashboardIcon" })
  end
  table.insert(chunks, { "   │   ", hl = "SnacksDashboardDir" })
  table.insert(chunks, { " " .. ver, hl = "SnacksDashboardKey" })
  table.insert(chunks, { "   │   ", hl = "SnacksDashboardDir" })
  table.insert(chunks, { "󰥔 " .. now, hl = "SnacksDashboardSpecial" })
  return chunks
end

---@type LazySpec
return {
  -- 1. Snacks.nvim: Spacious Vertical SUPERNVIM Dashboard + Smooth Scroll + Animated Indent + Fancy UI
  {
    "folke/snacks.nvim",
    opts = function(_, opts)
      opts.dashboard = {
        width = 74,
        row = nil,
        preset = {
          header = SUPERNVIM_HEADER,
          keys = {
            { icon = " ", key = "f", desc = "Find File          搜索文件", action = ":lua Snacks.dashboard.pick('files')" },
            { icon = " ", key = "w", desc = "Live Grep          全局搜词", action = ":lua Snacks.dashboard.pick('live_grep')" },
            { icon = " ", key = "r", desc = "Recent Files       最近打开", action = ":lua Snacks.dashboard.pick('oldfiles')" },
            { icon = "󰉋 ", key = "e", desc = "File Explorer      文件目录树", action = ":Neotree toggle" },
            { icon = " ", key = "n", desc = "New File           新建空白文件", action = ":ene | startinsert" },
            { icon = " ", key = "s", desc = "Restore Session    恢复上次会话", action = "<Leader>Sl" },
            { icon = "󰒲 ", key = "l", desc = "Lazy Plugins       插件管理", action = ":Lazy" },
            { icon = "󱌣 ", key = "m", desc = "Mason Tools        LSP / 工具管理", action = ":Mason" },
            { icon = " ", key = "q", desc = "Quit SuperNvim     退出", action = ":qa" },
          },
        },
        sections = {
          { section = "header", padding = 1 },
          function()
            return {
              align = "center",
              padding = 2,
              text = telemetry_bar(),
            }
          end,
          {
            icon = "⚡ ",
            title = "Quick Actions",
            section = "keys",
            indent = 2,
            gap = 0,
            padding = 2,
          },
          {
            icon = "󰋚 ",
            title = "Recent Files",
            section = "recent_files",
            limit = 5,
            indent = 2,
            padding = 2,
          },
          {
            icon = "󰙅 ",
            title = "Projects",
            section = "projects",
            limit = 4,
            indent = 2,
            padding = 2,
          },
          { section = "startup", padding = 1 },
        },
      }

      -- Buttery smooth scrolling
      opts.scroll = {
        enabled = true,
        animate = {
          duration = { step = 12, total = 180 },
          easing = "outQuad",
        },
      }

      -- Animated ice-blue indent scope guides
      opts.indent = vim.tbl_deep_extend("force", opts.indent or {}, {
        enabled = true,
        indent = { char = "▏", hl = "SnacksIndent" },
        scope = {
          enabled = true,
          char = "▎",
          underline = false,
          hl = "SnacksIndentScope",
        },
        animate = {
          enabled = true,
          style = "out",
          easing = "outQuad",
          duration = { step = 14, total = 200 },
        },
      })

      -- Fancy floating rounded notifications
      opts.notifier = vim.tbl_deep_extend("force", opts.notifier or {}, {
        enabled = true,
        style = "fancy",
        top_down = true,
        timeout = 2800,
      })

      -- Clean floating rounded input box
      opts.input = vim.tbl_deep_extend("force", opts.input or {}, {
        enabled = true,
      })

      -- Sleek modern picker layout
      opts.picker = vim.tbl_deep_extend("force", opts.picker or {}, {
        ui_select = true,
        layout = {
          cycle = true,
          preset = function() return vim.o.columns >= 120 and "default" or "vertical" end,
        },
      })
    end,
  },

  -- 2. Heirline: Floating DeepSeek Capsule Statusline (matches SketchyBar pills!)
  {
    "rebelot/heirline.nvim",
    opts = function(_, opts)
      local status = require "astroui.status"

      local mode_map = {
        n = { name = "NORMAL", bg = "#2563eb", fg = "#f4f8ff" },
        no = { name = "OP-PEND", bg = "#2563eb", fg = "#f4f8ff" },
        i = { name = "INSERT", bg = "#1f8a65", fg = "#f4f8ff" },
        ic = { name = "INSERT", bg = "#1f8a65", fg = "#f4f8ff" },
        v = { name = "VISUAL", bg = "#6d5bd0", fg = "#f4f8ff" },
        V = { name = "V-LINE", bg = "#6d5bd0", fg = "#f4f8ff" },
        ["\22"] = { name = "V-BLOCK", bg = "#6d5bd0", fg = "#f4f8ff" },
        c = { name = "COMMAND", bg = "#b87d3b", fg = "#f4f8ff" },
        R = { name = "REPLACE", bg = "#c94a6a", fg = "#f4f8ff" },
        t = { name = "TERM", bg = "#187a94", fg = "#f4f8ff" },
      }

      local function current_mode()
        local m = vim.fn.mode(1)
        return mode_map[m] or mode_map[m:sub(1, 1)] or { name = m:upper(), bg = "#2563eb", fg = "#f4f8ff" }
      end

      local function capsule(bg, fg, provider_fn, cond_fn)
        return {
          condition = cond_fn,
          { provider = " ", hl = { fg = bg, bg = "NONE" } },
          {
            provider = provider_fn,
            hl = { fg = fg, bg = bg, bold = true },
          },
          { provider = "", hl = { fg = bg, bg = "NONE" } },
        }
      end

      local mode_pill = {
        {
          provider = " ",
          hl = function() return { fg = current_mode().bg, bg = "NONE" } end,
        },
        {
          provider = function() return "✦ " .. current_mode().name end,
          hl = function()
            local m = current_mode()
            return { fg = m.fg, bg = m.bg, bold = true }
          end,
        },
        {
          provider = "",
          hl = function() return { fg = current_mode().bg, bg = "NONE" } end,
        },
      }

      local git_pill = capsule("#162c54", "#67d5ff", function()
        local head = vim.b.gitsigns_head
        return " " .. (head or "")
      end, function() return vim.b.gitsigns_head ~= nil and vim.b.gitsigns_head ~= "" end)

      local lsp_pill = capsule("#162c54", "#6ee7b7", function()
        local clients = vim.lsp.get_clients { bufnr = 0 }
        local names = {}
        for _, c in ipairs(clients) do
          if c.name ~= "null-ls" then table.insert(names, c.name) end
        end
        if #names == 0 then return "LSP" end
        return " " .. table.concat(names, ",")
      end, function() return #vim.lsp.get_clients { bufnr = 0 } > 0 end)

      local loc_pill = capsule("#1d3c73", "#f4f8ff", function()
        local line = vim.fn.line "."
        local col = vim.fn.col "."
        local total = math.max(1, vim.fn.line "$")
        local pct = math.floor(line * 100 / total)
        return string.format("󰍎 %d:%d · %d%%%%", line, col, pct)
      end)

      opts.statusline = {
        hl = { fg = "#eaf2ff", bg = "NONE" },
        mode_pill,
        git_pill,
        { provider = " " },
        status.component.file_info {
          filename = { modify = ":t" },
          filetype = false,
          hl = { fg = "#eaf2ff", bg = "NONE", bold = true },
          surround = false,
        },
        status.component.git_diff { surround = false, hl = { bg = "NONE" } },
        status.component.diagnostics { surround = false, hl = { bg = "NONE" } },
        status.component.fill { hl = { bg = "NONE" } },
        status.component.cmd_info { surround = false, hl = { fg = "#8da6ce", bg = "NONE" } },
        status.component.fill { hl = { bg = "NONE" } },
        lsp_pill,
        loc_pill,
        { provider = " " },
      }

      return opts
    end,
  },

  -- 3. Which-Key: Compact Helix-style floating rounded card in bottom-right
  {
    "folke/which-key.nvim",
    opts = {
      preset = "helix",
      win = {
        border = "rounded",
        padding = { 1, 2 },
      },
      icons = {
        separator = "➜",
        group = "✦ ",
      },
    },
  },

  -- 4. Neo-tree: Sleek rounded popups, clean 32-col width & active file follow
  {
    "nvim-neo-tree/neo-tree.nvim",
    opts = {
      popup_border_style = "rounded",
      window = {
        width = 32,
      },
      filesystem = {
        follow_current_file = { enabled = true },
        hijack_netrw_behavior = "open_current",
      },
    },
  },

  -- 5. Global UI polish: rounded borders, single global statusline, clean cmdheight
  {
    "AstroNvim/astrocore",
    opts = {
      options = {
        opt = {
          laststatus = 3,
          winborder = "rounded",
          pumheight = 12,
          scrolloff = 6,
          sidescrolloff = 8,
          cursorline = true,
        },
      },
    },
  },
}

---@type LazySpec
return {
  {
    "catppuccin/nvim",
    name = "catppuccin",
    opts = {
      flavour = "mocha",
      background = {
        light = "latte",
        dark = "mocha",
      },
      transparent_background = true,
      float = {
        transparent = true,
        solid = false,
      },
      term_colors = true,
      dim_inactive = { enabled = false },
      auto_integrations = true,
      custom_highlights = function()
        local border = { fg = "#4d8bff", bg = "NONE" }
        local subtle_border = { fg = "#334d7a", bg = "NONE" }
        local transparent = { bg = "NONE" }
        return {
          -- Core & splits (inherit Kitty's frosted DeepSeek Abyss Glass)
          Normal = transparent,
          NormalNC = transparent,
          NormalSB = transparent,
          SignColumn = transparent,
          FoldColumn = transparent,
          EndOfBuffer = transparent,
          LineNr = { fg = "#5c76a3", bg = "NONE" },
          CursorLineNr = { fg = "#7cc4ff", bg = "NONE", bold = true },
          CursorLine = { bg = "#142647" },
          Visual = { bg = "#1f3c70" },
          WinSeparator = { fg = "#3b5b8f", bg = "NONE", bold = true },
          VertSplit = { fg = "#3b5b8f", bg = "NONE", bold = true },

          -- Floats & popups
          NormalFloat = transparent,
          FloatBorder = border,
          FloatTitle = { fg = "#7cc4ff", bg = "NONE", bold = true },
          Pmenu = transparent,
          PmenuBorder = subtle_border,
          PmenuSel = { fg = "#f4f8ff", bg = "#1f3c70", bold = true },

          -- Bars
          StatusLine = transparent,
          StatusLineNC = transparent,
          TabLine = transparent,
          TabLineFill = transparent,
          WinBar = transparent,
          WinBarNC = transparent,

          -- File trees & pickers (Neo-tree, Telescope, Snacks, Which-Key)
          NeoTreeNormal = transparent,
          NeoTreeNormalNC = transparent,
          NeoTreeEndOfBuffer = transparent,
          NeoTreeWinSeparator = { fg = "#3b5b8f", bg = "NONE" },
          TelescopeNormal = transparent,
          TelescopeBorder = border,
          TelescopePromptNormal = transparent,
          TelescopePromptBorder = border,
          TelescopeResultsNormal = transparent,
          TelescopeResultsBorder = subtle_border,
          TelescopePreviewNormal = transparent,
          TelescopePreviewBorder = subtle_border,
          SnacksNormal = transparent,
          SnacksPicker = transparent,
          SnacksPickerBorder = border,
          SnacksDashboardNormal = transparent,
          SnacksDashboardHeader = { fg = "#67d5ff", bg = "NONE", bold = true },
          SnacksDashboardTitle = { fg = "#7cc4ff", bg = "NONE", bold = true },
          SnacksDashboardIcon = { fg = "#6ee7b7", bg = "NONE" },
          SnacksDashboardKey = { fg = "#f6d8ae", bg = "NONE", bold = true },
          SnacksDashboardDesc = { fg = "#eaf2ff", bg = "NONE" },
          SnacksDashboardFile = { fg = "#dce9fc", bg = "NONE" },
          SnacksDashboardDir = { fg = "#8da6ce", bg = "NONE" },
          SnacksDashboardFooter = { fg = "#8da6ce", bg = "NONE", italic = true },
          SnacksDashboardSpecial = { fg = "#67d5ff", bg = "NONE", bold = true },
          SnacksIndent = { fg = "#22385e", bg = "NONE" },
          SnacksIndentScope = { fg = "#67d5ff", bg = "NONE" },
          SnacksNotifierBorderInfo = { fg = "#7cc4ff", bg = "NONE" },
          SnacksNotifierBorderWarn = { fg = "#f6d8ae", bg = "NONE" },
          SnacksNotifierBorderError = { fg = "#ff7b9c", bg = "NONE" },
          SnacksNotifierTitleInfo = { fg = "#67d5ff", bg = "NONE", bold = true },
          SnacksNotifierTitleWarn = { fg = "#f6d8ae", bg = "NONE", bold = true },
          SnacksNotifierTitleError = { fg = "#ff7b9c", bg = "NONE", bold = true },
          WhichKeyNormal = transparent,
          WhichKeyFloat = transparent,
          WhichKeyBorder = border,
          WhichKeyTitle = { fg = "#67d5ff", bg = "NONE", bold = true },
          WhichKeyGroup = { fg = "#7cc4ff", bg = "NONE", bold = true },
          WhichKeyDesc = { fg = "#eaf2ff", bg = "NONE" },
          WhichKeyValue = { fg = "#8da6ce", bg = "NONE" },
        }
      end,
      integrations = {
        aerial = true,
        blink_cmp = { style = "bordered" },
        dap = true,
        dap_ui = true,
        gitsigns = true,
        mason = true,
        mini = { enabled = true },
        native_lsp = { enabled = true },
        neotree = true,
        snacks = { indent_scope_color = "blue" },
        treesitter = true,
        which_key = true,
      },
    },
  },
  {
    "AstroNvim/astrocore",
    opts = {
      options = {
        opt = {
          -- Clean box-drawing characters for split boundaries over translucent glass
          fillchars = {
            vert = "┃",
            horiz = "━",
            horizup = "┻",
            horizdown = "┳",
            vertleft = "┫",
            vertright = "┣",
            verthoriz = "╋",
          },
        },
        g = vim.g.neovide and {
          neovide_opacity = 0.78,
          neovide_normal_opacity = 0.78,
          neovide_window_blurred = true,
        } or {},
      },
    },
  },
  {
    "AstroNvim/astroui",
    ---@type AstroUIOpts
    opts = {
      colorscheme = "catppuccin-mocha",
    },
  },
  {
    -- AstroNvim v5's native Nerd Font icon provider. It also provides a
    -- nvim-web-devicons compatibility layer for plugins that expect it.
    "nvim-mini/mini.icons",
    opts = {
      style = "glyph",
    },
  },
}

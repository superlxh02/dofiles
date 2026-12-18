local function toggle_markdown_mode()
  local ok, rm = pcall(require, "render-markdown")
  if not ok then
    vim.notify("render-markdown.nvim 未加载", vim.log.levels.WARN)
    return
  end

  local enabled = require("render-markdown.state").enabled
  if enabled then
    rm.disable()
    vim.opt_local.conceallevel = 0
    vim.opt_local.wrap = false
    vim.opt_local.linebreak = false
    vim.notify("Markdown: 代码模式（纯源码）", vim.log.levels.INFO, { title = "Markdown" })
  else
    rm.enable()
    vim.opt_local.conceallevel = 3
    vim.opt_local.wrap = true
    vim.opt_local.linebreak = true
    vim.notify("Markdown: 阅读模式（渲染预览）", vim.log.levels.INFO, { title = "Markdown" })
  end
end

---@type LazySpec
return {
  {
    "MeanderingProgrammer/render-markdown.nvim",
    opts = {
      file_types = { "markdown", "markdown.mdx" },
      render_modes = { "n", "c", "t" },
      anti_conceal = {
        enabled = true,
        ignore = {
          code_background = true,
          sign = true,
        },
      },
      win_options = {
        conceallevel = { default = 0, rendered = 3 },
        concealcursor = { default = "", rendered = "nc" },
      },
      heading = {
        enabled = true,
        sign = true,
        position = "overlay",
        icons = { "󰲡 ", "󰲣 ", "󰲥 ", "󰲧 ", "󰲩 ", "󰲫 " },
        width = "full",
        left_pad = 1,
        border = false,
      },
      code = {
        enabled = true,
        sign = true,
        style = "full",
        position = "left",
        language_pad = 1,
        language_icon = true,
        language_name = true,
        width = "full",
        left_pad = 2,
        right_pad = 2,
        border = "thin",
      },
      dash = {
        enabled = true,
        icon = "─",
        width = "full",
      },
      bullet = {
        enabled = true,
        icons = { "●", "○", "◆", "◇" },
        right_pad = 1,
      },
      checkbox = {
        enabled = true,
        unchecked = { icon = "󰄱 " },
        checked = { icon = "󰱒 " },
      },
      quote = {
        enabled = true,
        icon = "▋",
        repeat_linebreak = true,
      },
      pipe_table = {
        enabled = true,
        preset = "round",
        style = "full",
        cell = "padded",
      },
      callout = {
        note = { raw = "[!NOTE]", rendered = "󰋽 Note", highlight = "RenderMarkdownInfo" },
        tip = { raw = "[!TIP]", rendered = "󰌶 Tip", highlight = "RenderMarkdownSuccess" },
        important = { raw = "[!IMPORTANT]", rendered = "󰅾 Important", highlight = "RenderMarkdownHint" },
        warning = { raw = "[!WARNING]", rendered = "󰀪 Warning", highlight = "RenderMarkdownWarn" },
        caution = { raw = "[!CAUTION]", rendered = "󰳦 Caution", highlight = "RenderMarkdownError" },
      },
      link = {
        enabled = true,
        image = "󰥶 ",
        email = "󰀓 ",
        hyperlink = "󰌹 ",
        wiki = { icon = "󱗖 " },
      },
      sign = { enabled = true },
      indent = {
        enabled = false,
      },
    },
  },
  {
    "AstroNvim/astrocore",
    ---@type AstroCoreOpts
    opts = function(_, opts)
      local maps = opts.mappings
      -- 一键切换 Markdown 阅读模式 / 代码模式
      maps.n["<Leader>m"] = { toggle_markdown_mode, desc = "Toggle Markdown reading/code mode" }
      maps.n["<Leader>Mr"] = { toggle_markdown_mode, desc = "Toggle Markdown reading/code mode" }
      maps.n["<Leader>Mv"] = { "<Cmd>RenderMarkdown preview<CR>", desc = "Preview inside Neovim (split)" }

      -- 打开 Markdown 文件时默认启用软折行以提升阅读体验
      opts.autocmds = opts.autocmds or {}
      opts.autocmds.markdown_reading_defaults = {
        {
          event = "FileType",
          pattern = { "markdown", "markdown.mdx" },
          callback = function()
            vim.opt_local.wrap = true
            vim.opt_local.linebreak = true
          end,
        },
      }
    end,
  },
}

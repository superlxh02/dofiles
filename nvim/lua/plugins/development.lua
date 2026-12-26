local function paste_clipboard()
  vim.api.nvim_paste(vim.fn.getreg "+", true, -1)
end

local function select_all_normal()
  vim.cmd "normal! ggVG"
end

local function select_all_insert()
  local keys = vim.api.nvim_replace_termcodes("<Esc>ggVG", true, false, true)
  vim.api.nvim_feedkeys(keys, "n", false)
end

local function paste_over_visual()
  local reg = vim.fn.getreg "+"
  local change = vim.api.nvim_replace_termcodes('"_c', true, false, true)
  vim.api.nvim_feedkeys(change, "n", false)
  vim.schedule(function()
    vim.api.nvim_paste(reg, true, -1)
    local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
    vim.api.nvim_feedkeys(esc, "n", false)
  end)
end

-- Tell Kitty (directly or through tmux passthrough) when Neovim has focus, so
-- Cmd+A / Cmd+C / Cmd+V / Cmd+X route to Neovim while keeping terminal defaults outside Neovim.
local function set_kitty_nvim_var(active)
  if vim.g.neovide or #vim.api.nvim_list_uis() == 0 then return end
  if not (vim.env.KITTY_WINDOW_ID or vim.env.TERM == "xterm-kitty" or vim.env.TMUX) then return end
  local b64 = active and "MQ==" or ""
  local osc = string.format("\027]1337;SetUserVar=IS_NVIM=%s\007", b64)
  if vim.env.TMUX and vim.env.TMUX ~= "" then
    osc = "\027Ptmux;\027" .. osc .. "\027\\"
  end
  pcall(vim.fn.chansend, vim.v.stderr, osc)
end

local kitty_grp = vim.api.nvim_create_augroup("KittyNvimFocusVar", { clear = true })
vim.api.nvim_create_autocmd({ "VimEnter", "VimResume", "FocusGained" }, {
  group = kitty_grp,
  callback = function() set_kitty_nvim_var(true) end,
})
vim.api.nvim_create_autocmd({ "VimLeave", "VimSuspend", "FocusLost" }, {
  group = kitty_grp,
  callback = function() set_kitty_nvim_var(false) end,
})

-- Auto-switch macOS input source back to ABC English when leaving Insert/Cmdline
-- or returning to Neovim in Normal mode (uses macism, with fallback to our im-switch).
local DEFAULT_IM = "com.apple.keylayout.ABC"
local function switch_to_english_im()
  if vim.fn.has "mac" ~= 1 or #vim.api.nvim_list_uis() == 0 then return end
  if vim.fn.executable "macism" == 1 then
    vim.system({ "macism", DEFAULT_IM })
  else
    local fallback = vim.fn.expand "~/.config/sketchybar/im-switch"
    if vim.fn.executable(fallback) == 1 then
      vim.system({ fallback, "set", DEFAULT_IM })
    end
  end
end

local im_grp = vim.api.nvim_create_augroup("AutoEnglishInputMethod", { clear = true })
vim.api.nvim_create_autocmd({ "VimEnter", "InsertLeave", "CmdlineLeave" }, {
  group = im_grp,
  callback = switch_to_english_im,
})
vim.api.nvim_create_autocmd("FocusGained", {
  group = im_grp,
  callback = function()
    local m = vim.api.nvim_get_mode().mode
    if m ~= "i" and m ~= "R" and m ~= "c" then switch_to_english_im() end
  end,
})

local function bottom_panel_height()
  return math.max(6, math.floor(vim.o.lines / 4))
end

local function bottom_terminal()
  vim.cmd(("1ToggleTerm size=%d direction=horizontal"):format(bottom_panel_height()))
end

local function floating_terminal()
  vim.cmd "2ToggleTerm direction=float"
end

local function find_in_file()
  require("spectre").open_file_search()
end

local function find_in_project()
  require("spectre").open()
end

local function find_files()
  require("snacks").picker.files {
    hidden = vim.tbl_get((vim.uv or vim.loop).fs_stat ".git" or {}, "type") == "directory",
    layout = { preset = "select" },
  }
end

local function after_escape(callback)
  return function()
    local escape = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
    vim.api.nvim_feedkeys(escape, "nx", false)
    vim.schedule(callback)
  end
end

---@type LazySpec
return {
  {
    "AstroNvim/astrocore",
    ---@type AstroCoreOpts
    opts = {
      diagnostics = {
        update_in_insert = true,
      },
      options = {
        opt = {
          clipboard = "unnamedplus",
          number = true,
          relativenumber = true,
          signcolumn = "yes",
        },
      },
      mappings = {
        n = {
          -- These are also the default AstroNvim mappings; keeping them here makes
          -- the requested keys explicit and protects them from future overrides.
          ["<Leader>e"] = { "<Cmd>Neotree toggle<CR>", desc = "Toggle file explorer" },
          ["<Leader>a"] = { function() require("aerial").toggle() end, desc = "Toggle symbol outline" },

          ["<F7>"] = { bottom_terminal, desc = "Bottom terminal" },
          ["<F8>"] = { floating_terminal, desc = "Floating terminal" },
          ["<C-S-`>"] = { bottom_terminal, desc = "Bottom terminal" },
          ["<C-S-/>"] = { floating_terminal, desc = "Floating terminal" },

          ["<D-f>"] = { find_in_file, desc = "Search/replace current file" },
          ["<D-S-f>"] = { find_in_project, desc = "Search/replace workspace" },
          ["<D-p>"] = { find_files, desc = "Find files" },
          ["<F2>"] = { find_in_file, desc = "Search/replace current file (Cmd+F)" },
          ["<F3>"] = { find_in_project, desc = "Search/replace workspace (Cmd+Shift+F)" },
          ["<F4>"] = { find_files, desc = "Find files (Cmd+P)" },

          ["<D-a>"] = { select_all_normal, desc = "Select all" },
          ["<C-M-a>"] = { select_all_normal, desc = "Select all (Cmd+A)" },
          ["<D-c>"] = { '"+yy', desc = "Copy line" },
          ["<C-M-c>"] = { '"+yy', desc = "Copy line (Cmd+C)" },
          ["<D-x>"] = { '"+dd', desc = "Cut line" },
          ["<C-M-x>"] = { '"+dd', desc = "Cut line (Cmd+X)" },
          ["<D-v>"] = { paste_clipboard, desc = "Paste" },
          ["<C-M-v>"] = { paste_clipboard, desc = "Paste (Cmd+V)" },
          ["<D-z>"] = { "u", desc = "Undo" },
          ["<D-S-z>"] = { "<C-r>", desc = "Redo" },
          ["<D-s>"] = { "<Cmd>write<CR>", desc = "Save file" },

          -- Disable Vim command-line history window (prevents accidental q: instead of :q)
          ["q:"] = { "<Nop>", desc = "Disable command-line window" },
          ["q/"] = { "<Nop>", desc = "Disable search history window" },
          ["q?"] = { "<Nop>", desc = "Disable backward search history window" },
        },
        i = {
          ["<F7>"] = { bottom_terminal, desc = "Bottom terminal" },
          ["<F8>"] = { floating_terminal, desc = "Floating terminal" },
          ["<C-S-`>"] = { bottom_terminal, desc = "Bottom terminal" },
          ["<C-S-/>"] = { floating_terminal, desc = "Floating terminal" },
          ["<D-f>"] = { after_escape(find_in_file), desc = "Search/replace current file" },
          ["<D-S-f>"] = { after_escape(find_in_project), desc = "Search/replace workspace" },
          ["<D-p>"] = { after_escape(find_files), desc = "Find files" },
          ["<F2>"] = { after_escape(find_in_file), desc = "Search/replace current file (Cmd+F)" },
          ["<F3>"] = { after_escape(find_in_project), desc = "Search/replace workspace (Cmd+Shift+F)" },
          ["<F4>"] = { after_escape(find_files), desc = "Find files (Cmd+P)" },
          ["<D-a>"] = { select_all_insert, desc = "Select all" },
          ["<C-M-a>"] = { select_all_insert, desc = "Select all (Cmd+A)" },
          ["<D-c>"] = { '<C-o>"+yy', desc = "Copy line" },
          ["<C-M-c>"] = { '<C-o>"+yy', desc = "Copy line (Cmd+C)" },
          ["<D-x>"] = { '<C-o>"+dd', desc = "Cut line" },
          ["<C-M-x>"] = { '<C-o>"+dd', desc = "Cut line (Cmd+X)" },
          ["<D-v>"] = { paste_clipboard, desc = "Paste" },
          ["<C-M-v>"] = { paste_clipboard, desc = "Paste (Cmd+V)" },
          ["<D-z>"] = { "<C-o>u", desc = "Undo" },
          ["<D-S-z>"] = { "<C-o><C-r>", desc = "Redo" },
          ["<D-s>"] = { "<Esc><Cmd>write<CR>a", desc = "Save file" },
        },
        v = {
          ["<D-f>"] = { after_escape(find_in_file), desc = "Search/replace current file" },
          ["<D-S-f>"] = { after_escape(find_in_project), desc = "Search/replace workspace" },
          ["<D-p>"] = { after_escape(find_files), desc = "Find files" },
          ["<F2>"] = { after_escape(find_in_file), desc = "Search/replace current file (Cmd+F)" },
          ["<F3>"] = { after_escape(find_in_project), desc = "Search/replace workspace (Cmd+Shift+F)" },
          ["<F4>"] = { after_escape(find_files), desc = "Find files (Cmd+P)" },
          ["<D-a>"] = { "<Esc>ggVG", desc = "Select all" },
          ["<C-M-a>"] = { "<Esc>ggVG", desc = "Select all (Cmd+A)" },
          ["<D-c>"] = { '"+y', desc = "Copy selection" },
          ["<C-M-c>"] = { '"+y', desc = "Copy selection (Cmd+C)" },
          ["<D-x>"] = { '"+d', desc = "Cut selection" },
          ["<C-M-x>"] = { '"+d', desc = "Cut selection (Cmd+X)" },
          ["<D-v>"] = { paste_over_visual, desc = "Paste over selection" },
          ["<C-M-v>"] = { paste_over_visual, desc = "Paste over selection (Cmd+V)" },
        },
        c = {
          ["<D-v>"] = { "<C-r>+", desc = "Paste" },
          ["<C-M-v>"] = { "<C-r>+", desc = "Paste (Cmd+V)" },
        },
        t = {
          ["<F7>"] = { bottom_terminal, desc = "Bottom terminal" },
          ["<F8>"] = { floating_terminal, desc = "Floating terminal" },
          ["<C-S-`>"] = { bottom_terminal, desc = "Bottom terminal" },
          ["<C-S-/>"] = { floating_terminal, desc = "Floating terminal" },
          ["<D-v>"] = { paste_clipboard, desc = "Paste" },
          ["<C-M-v>"] = { paste_clipboard, desc = "Paste (Cmd+V)" },
        },
      },
    },
  },

  {
    "akinsho/toggleterm.nvim",
    opts = {
      direction = "horizontal",
      size = function(term)
        if term.direction == "horizontal" then return bottom_panel_height() end
        return 80
      end,
      persist_size = false,
      float_opts = { border = "rounded" },
    },
  },

  {
    "Civitasv/cmake-tools.nvim",
    optional = true,
    opts = {
      -- Keep configure/build output in a VS Code-like bottom panel. ToggleTerm
      -- uses `botright split`, so it cannot split beside Neo-tree even when the
      -- file explorer had focus before the command was started.
      cmake_executor = {
        name = "toggleterm",
        opts = {
          direction = "horizontal",
          close_on_exit = false,
          auto_scroll = true,
          singleton = true,
        },
      },
      cmake_runner = {
        name = "toggleterm",
        opts = {
          direction = "horizontal",
          close_on_exit = false,
          auto_scroll = true,
          singleton = true,
        },
      },
    },
  },

  {
    "mrcjkb/rustaceanvim",
    optional = true,
    opts = {
      tools = {
        -- Cargo run/build/test output shares the same bottom terminal panel.
        executor = "toggleterm",
        test_executor = "toggleterm",
        crate_test_executor = "toggleterm",
      },
    },
  },

  -- Show variable values inline while a debug session is paused.
  {
    "theHamsta/nvim-dap-virtual-text",
    dependencies = { "mfussenegger/nvim-dap" },
    opts = {},
  },
}

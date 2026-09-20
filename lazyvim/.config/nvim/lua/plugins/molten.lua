-- ============================================================================
-- Jupyter Notebook Support for Neovim
-- ============================================================================
-- Workflow:
--   1. Open .ipynb -> displayed as Python with # %% cell markers
--   2. ,jj starts the kernel for this project's .venv (picker if none matches)
--   3. ]c / [c move between cells; ,jr runs the current cell
--   4. Save -> writes back to .ipynb (teammates use the same file in VS Code)
-- ============================================================================

local venv_path = vim.fn.expand("~/.local/share/nvim/molten-venv/bin")
vim.env.PATH = venv_path .. ":" .. vim.env.PATH

local jupyter = venv_path .. "/jupyter"

--- Pick the kernelspec whose interpreter is this project's .venv/bin/python.
--- Falls back to the Molten picker when no project kernel is registered.
local function smart_init()
  local root = vim.fs.root(0, { ".venv", "pyproject.toml", ".git" }) or vim.uv.cwd()
  -- Compare the venv symlink path, not realpath: many uv venvs share the same mise Python.
  local venv_python = root .. "/.venv/bin/python"

  local ok, specs = pcall(function()
    return vim.json.decode(vim.fn.system({ jupyter, "kernelspec", "list", "--json" }))
  end)

  if ok and specs and specs.kernelspecs and vim.uv.fs_stat(venv_python) then
    for name, spec in pairs(specs.kernelspecs) do
      local argv = spec.spec and spec.spec.argv
      local interp = argv and argv[1]
      if interp == venv_python then
        vim.notify("Molten: " .. name, vim.log.levels.INFO, { title = "Jupyter" })
        return vim.cmd({ cmd = "MoltenInit", args = { name } })
      end
    end
  end

  vim.cmd("MoltenInit")
end

local function list_kernels()
  local out = vim.fn.system({ jupyter, "kernelspec", "list" })
  vim.notify(out, vim.log.levels.INFO, { title = "Jupyter kernels" })
end

local function toggle_virt_text()
  vim.g.molten_virt_text_output = not vim.g.molten_virt_text_output
  vim.notify(
    "Virtual text output: " .. (vim.g.molten_virt_text_output and "on" or "off"),
    vim.log.levels.INFO,
    { title = "Molten" }
  )
end

return {
  -- ============================================================================
  -- Jupytext: Convert .ipynb <-> Python (percent format with # %% markers)
  -- ============================================================================
  {
    "GCBallesteros/jupytext.nvim",
    lazy = false,
    build = function()
      local pip = vim.fn.expand("~/.local/share/nvim/molten-venv/bin/pip")
      vim.fn.system({ pip, "install", "--upgrade", "jupytext", "-q" })
    end,
    config = function()
      require("jupytext").setup({
        style = "percent",
        output_extension = "auto",
        force_ft = "python",
      })
    end,
  },

  -- ============================================================================
  -- Inline plots (Ghostty / kitty graphics protocol)
  -- ============================================================================
  {
    "3rd/image.nvim",
    build = false, -- magick_cli uses /usr/bin/magick; skip the luarock
    lazy = true, -- molten pulls this in; skip dashboard so a bad clone can't crash startup
    opts = {
      backend = "kitty",
      processor = "magick_cli",
      max_width = 100,
      max_height = 12,
      max_height_window_percentage = math.huge,
      max_width_window_percentage = math.huge,
      window_overlap_clear_enabled = true,
    },
    config = function(_, opts)
      local ok, image = pcall(require, "image")
      if not ok then
        vim.notify("image.nvim failed to load: " .. tostring(image), vim.log.levels.WARN)
        vim.g.molten_image_provider = "none"
        return
      end
      image.setup(opts)
    end,
  },

  -- snacks.nvim also speaks the kitty protocol; keep it off so it doesn't fight image.nvim
  {
    "folke/snacks.nvim",
    opts = {
      image = { enabled = false },
    },
  },

  -- ============================================================================
  -- Molten.nvim: Interactive code execution with Jupyter kernels
  -- ============================================================================
  {
    "benlubas/molten-nvim",
    version = "^1.0.0",
    dependencies = { "3rd/image.nvim" },
    build = ":UpdateRemotePlugins",
    init = function()
      vim.g.python3_host_prog = vim.fn.expand("~/.local/share/nvim/molten-venv/bin/python")

      vim.g.molten_auto_open_output = true
      vim.g.molten_output_win_max_height = 50
      vim.g.molten_output_win_style = "minimal"
      vim.g.molten_wrap_output = true
      vim.g.molten_virt_text_output = false
      vim.g.molten_image_provider = "image.nvim"
    end,
    keys = {
      -- Top level
      { "<leader>jj", smart_init, desc = "Init kernel" },
      { "<leader>jl", ":MoltenEvaluateLine<CR>", desc = "Run line" },
      { "<leader>jv", ":<C-u>MoltenEvaluateVisual<CR>gv", mode = "v", desc = "Run selection" },
      { "<leader>je", ":MoltenEvaluateOperator<CR>", desc = "Run operator" },
      { "<leader>ja", ":MoltenReevaluateAll<CR>", desc = "Run all cells" },

      -- Kernel
      { "<leader>jki", ":MoltenInit<CR>", desc = "Init (picker)" },
      { "<leader>jkI", ":MoltenInfo<CR>", desc = "Kernel info" },
      { "<leader>jkr", ":MoltenRestart<CR>", desc = "Restart" },
      { "<leader>jkR", ":MoltenRestart!<CR>", desc = "Restart & clear" },
      { "<leader>jkx", ":MoltenInterrupt<CR>", desc = "Interrupt" },
      { "<leader>jkq", ":MoltenDeinit<CR>", desc = "Stop kernel" },
      { "<leader>jkl", list_kernels, desc = "List kernels" },

      -- Output
      { "<leader>joo", ":noautocmd MoltenEnterOutput<CR>", desc = "Enter output" },
      { "<leader>joh", ":MoltenHideOutput<CR>", desc = "Hide output" },
      { "<leader>jos", ":MoltenShowOutput<CR>", desc = "Show output" },
      { "<leader>jod", ":MoltenDelete<CR>", desc = "Delete output" },
      { "<leader>jon", ":MoltenNext<CR>", desc = "Next cell" },
      { "<leader>jop", ":MoltenPrev<CR>", desc = "Prev cell" },
      { "<leader>jor", ":MoltenReevaluateCell<CR>", desc = "Re-run cell" },
      { "<leader>job", ":MoltenOpenInBrowser<CR>", desc = "Open in browser" },
      { "<leader>joi", ":MoltenImagePopup<CR>", desc = "Image popup" },
      { "<leader>jot", toggle_virt_text, desc = "Toggle virtual text" },

      -- Notebook
      { "<leader>jne", ":MoltenExportOutput!<CR>", desc = "Export outputs" },
      { "<leader>jni", ":MoltenImportOutput<CR>", desc = "Import outputs" },
      { "<leader>jns", ":MoltenSave<CR>", desc = "Save session" },
      { "<leader>jnl", ":MoltenLoad<CR>", desc = "Load session" },
    },
  },

  -- ============================================================================
  -- Cell Navigation: Jump between # %% markers
  -- ============================================================================
  {
    "GCBallesteros/NotebookNavigator.nvim",
    dependencies = {
      "nvim-mini/mini.comment",
      "benlubas/molten-nvim",
    },
    event = "VeryLazy",
    config = function()
      require("notebook-navigator").setup({
        repl_provider = "molten",
        cell_markers = { python = "# %%" },
      })
    end,
    keys = {
      { "]c", function() require("notebook-navigator").move_cell("d") end, desc = "Next cell" },
      { "[c", function() require("notebook-navigator").move_cell("u") end, desc = "Prev cell" },
      { "<leader>jr", function() require("notebook-navigator").run_cell() end, desc = "Run cell" },
      { "<leader>jR", function() require("notebook-navigator").run_and_move() end, desc = "Run & next" },
    },
  },

  -- ============================================================================
  -- Which-key groups
  -- ============================================================================
  {
    "folke/which-key.nvim",
    opts = {
      spec = {
        { "<leader>j", group = "Jupyter" },
        { "<leader>jk", group = "Kernel" },
        { "<leader>jo", group = "Output" },
        { "<leader>jn", group = "Notebook" },
      },
    },
  },

  -- ============================================================================
  -- Treesitter: Python support
  -- ============================================================================
  {
    "nvim-treesitter/nvim-treesitter",
    opts = function(_, opts)
      vim.list_extend(opts.ensure_installed or {}, { "python" })
    end,
  },
}

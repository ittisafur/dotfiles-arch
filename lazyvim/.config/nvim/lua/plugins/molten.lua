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

--- True when image.nvim can query terminal pixel/cell size (real TTY, not IDE/dumb).
local function supports_inline_images()
  local term = vim.env.TERM or ""
  if term == "" or term == "dumb" then
    return false
  end
  -- Headless / no UI attached
  if #vim.api.nvim_list_uis() == 0 then
    return false
  end
  local ok_tty, tty = pcall(vim.uv.new_tty, 1, false)
  if not ok_tty or not tty then
    return false
  end
  local ok_size, width, height = pcall(vim.uv.tty_get_winsize, tty)
  pcall(function()
    tty:close()
  end)
  return ok_size and (width or 0) > 0 and (height or 0) > 0
end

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

  -- No registered kernel for this project's .venv: register it automatically when it
  -- has ipykernel (uv sync + ipykernel in pyproject), so no manual `ipykernel install`.
  if vim.uv.fs_stat(venv_python) then
    local has = vim.fn.system({ venv_python, "-c", "import ipykernel" })
    if vim.v.shell_error == 0 then
      local name = vim.fs.basename(root):gsub("[^%w_%-]", "_")
      local res = vim.fn.system({
        venv_python, "-m", "ipykernel", "install", "--user",
        "--name", name, "--display-name", name .. " (.venv)",
      })
      if vim.v.shell_error == 0 then
        vim.notify("Registered kernel '" .. name .. "' (.venv)", vim.log.levels.INFO, { title = "Jupyter" })
        return vim.cmd({ cmd = "MoltenInit", args = { name } })
      end
      vim.notify("ipykernel install failed: " .. res, vim.log.levels.WARN, { title = "Jupyter" })
    else
      vim.notify(
        "This project's .venv has no ipykernel - add it (uv add ipykernel). Using the picker.",
        vim.log.levels.WARN,
        { title = "Jupyter" }
      )
    end
  end

  vim.cmd("MoltenInit")
end

--- Insert a new cell (code or markdown) above/below the current one.
--- Markdown cells use jupytext's percent format: "# %% [markdown]" + "# " lines.
local function add_cell(where, kind)
  local buf = vim.api.nvim_get_current_buf()
  local total = vim.api.nvim_buf_line_count(buf)
  local cur = vim.api.nvim_win_get_cursor(0)[1]
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local function is_marker(l)
    return l:match("^# %%%%") ~= nil
  end
  -- start = line index (1-based) of the current cell's marker (or 1)
  local start = 1
  for i = cur, 1, -1 do
    if is_marker(lines[i]) then
      start = i
      break
    end
  end
  -- finish = last line of the current cell
  local finish = total
  for i = cur + 1, total do
    if is_marker(lines[i]) then
      finish = i - 1
      break
    end
  end
  local new = kind == "markdown" and { "", "# %% [markdown]", "# " } or { "", "# %%", "" }
  local at = where == "below" and finish or math.max(start - 1, 0)
  vim.api.nvim_buf_set_lines(buf, at, at, false, new)
  local row = at + #new
  vim.api.nvim_win_set_cursor(0, { row, 0 })
  vim.cmd("startinsert!")
end

local function delete_cell()
  local nn = require("notebook-navigator")
  local buf = vim.api.nvim_get_current_buf()
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local cur = vim.api.nvim_win_get_cursor(0)[1]
  local start, finish = 1, #lines
  for i = cur, 1, -1 do
    if lines[i]:match("^# %%%%") then
      start = i
      break
    end
  end
  for i = cur + 1, #lines do
    if lines[i]:match("^# %%%%") then
      finish = i - 1
      break
    end
  end
  vim.api.nvim_buf_set_lines(buf, start - 1, finish, false, {})
  return nn
end

--- Run every code cell in order (one Molten evaluation per cell), skipping
--- markdown/empty cells. from_current=true starts at the cell under the cursor.
local function run_all(from_current)
  if vim.fn.exists(":MoltenInit") ~= 2 then
    return vim.notify("Molten not registered", vim.log.levels.ERROR)
  end
  local buf = vim.api.nvim_get_current_buf()
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local cur = vim.api.nvim_win_get_cursor(0)[1]
  local cells, i = {}, 1
  while i <= #lines do
    if lines[i]:match("^# %%%%") then
      local j = i + 1
      while j <= #lines and not lines[j]:match("^# %%%%") do
        j = j + 1
      end
      table.insert(cells, { s = i, e = j - 1, md = lines[i]:match("%[markdown%]") ~= nil })
      i = j
    else
      i = i + 1
    end
  end
  local ran = 0
  for _, c in ipairs(cells) do
    local body = table.concat(vim.list_slice(lines, c.s + 1, c.e), ""):gsub("%s", "")
    if not c.md and body ~= "" and (not from_current or c.e >= cur) then
      local ok = pcall(vim.fn.MoltenEvaluateRange, c.s + 1, c.e)
      if not ok then
        vim.notify("No kernel attached - starting one. Run again after it is ready.", vim.log.levels.WARN, { title = "Jupyter" })
        return smart_init()
      end
      ran = ran + 1
    end
  end
  vim.notify("Ran " .. ran .. " cell(s)", vim.log.levels.INFO, { title = "Jupyter" })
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

--- jupytext.nvim writes a real `<name>.py` sidecar next to the notebook and only deletes
--- it on a clean BufUnload, and only if it did not exist before. If nvim is killed the
--- sidecar leaks and becomes "sticky" (never deleted again, and loaded instead of the
--- notebook). Remove sidecars that jupytext generated and git does not track.
local function drop_sidecar(ipynb)
  local py = vim.fn.fnamemodify(ipynb, ":p:r") .. ".py"
  if vim.fn.filereadable(py) ~= 1 then
    return
  end
  local head = table.concat(vim.fn.readfile(py, "", 15), "\n")
  if not head:find("format_name: percent", 1, true) or not head:find("jupytext", 1, true) then
    return
  end
  vim.fn.system({ "git", "-C", vim.fn.fnamemodify(py, ":h"), "ls-files", "--error-unmatch", py })
  if vim.v.shell_error == 0 then
    return -- tracked: an intentional jupytext pair
  end
  vim.fn.delete(py)
end

local function ensure_notebook_json(path)
  if vim.fn.filereadable(path) ~= 1 then
    return
  end

  local stat = vim.uv.fs_stat(path)
  if not stat then
    return
  end

  if stat.size == 0 then
    local template = {
      "{",
      '  "cells": [],',
      '  "metadata": {',
      '    "kernelspec": {',
      '      "display_name": "Python 3",',
      '      "language": "python",',
      '      "name": "python3"',
      "    }",
      "  },",
      '  "nbformat": 4,',
      '  "nbformat_minor": 5',
      "}",
    }
    vim.fn.writefile(template, path)
    return
  end

  local raw = table.concat(vim.fn.readfile(path), "\n")
  local ok = pcall(vim.json.decode, raw)
  if not ok then
    local backup = path .. ".broken-" .. os.date("%Y%m%d-%H%M%S")
    vim.fn.rename(path, backup)
    local template = {
      "{",
      '  "cells": [],',
      '  "metadata": {',
      '    "kernelspec": {',
      '      "display_name": "Python 3",',
      '      "language": "python",',
      '      "name": "python3"',
      "    }",
      "  },",
      '  "nbformat": 4,',
      '  "nbformat_minor": 5',
      "}",
    }
    vim.fn.writefile(template, path)
    vim.schedule(function()
      vim.notify(
        "Invalid notebook JSON repaired. Backup: " .. backup,
        vim.log.levels.WARN,
        { title = "jupytext guard" }
      )
    end)
  end
end

return {
  -- ============================================================================
  -- Jupytext: Convert .ipynb <-> Python (percent format with # %% markers)
  -- ============================================================================
  {
    "GCBallesteros/jupytext.nvim",
    lazy = false,
    build = function()
      -- uv venvs often lack bin/pip; prefer python -m pip (install/66-jupyter.sh also ships a shim).
      local python = vim.fn.expand("~/.local/share/nvim/molten-venv/bin/python")
      if vim.fn.executable(python) == 1 then
        vim.fn.system({ python, "-m", "pip", "install", "--upgrade", "jupytext", "-q" })
      end
    end,
    config = function()
      vim.api.nvim_create_autocmd("BufReadCmd", {
        pattern = "*.ipynb",
        group = vim.api.nvim_create_augroup("jupytext-guard", { clear = true }),
        callback = function(ev)
          ensure_notebook_json(ev.match)
          -- Runs before jupytext.nvim's own BufReadCmd, so a stale sidecar is regenerated.
          drop_sidecar(ev.match)
        end,
      })

      -- Safety net for exits where jupytext.nvim's BufUnload cleanup is missed.
      vim.api.nvim_create_autocmd({ "VimLeavePre", "BufDelete" }, {
        group = vim.api.nvim_create_augroup("jupytext-sidecar-cleanup", { clear = true }),
        callback = function(ev)
          if ev.event == "BufDelete" then
            local name = vim.api.nvim_buf_get_name(ev.buf)
            if vim.endswith(name, ".ipynb") then
              drop_sidecar(name)
            end
            return
          end
          for _, b in ipairs(vim.api.nvim_list_bufs()) do
            local name = vim.api.nvim_buf_get_name(b)
            if vim.endswith(name, ".ipynb") then
              drop_sidecar(name)
            end
          end
        end,
      })

      require("jupytext").setup({
        style = "percent",
        output_extension = "auto",
        force_ft = "python",
      })

      -- Keep notebook files valid so jupytext can always parse them.
      vim.api.nvim_create_autocmd("BufNewFile", {
        pattern = "*.ipynb",
        callback = function(ev)
          if vim.api.nvim_buf_line_count(ev.buf) == 1 and vim.fn.getline(1) == "" then
            local template = {
              "{",
              '  "cells": [],',
              '  "metadata": {',
              '    "kernelspec": {',
              '      "display_name": "Python 3",',
              '      "language": "python",',
              '      "name": "python3"',
              "    }",
              "  },",
              '  "nbformat": 4,',
              '  "nbformat_minor": 5',
              "}",
            }
            vim.api.nvim_buf_set_lines(ev.buf, 0, -1, false, template)
          end
        end,
      })

      vim.api.nvim_create_autocmd({ "FileType", "BufWinEnter" }, {
        pattern = { "python", "*.ipynb" },
        callback = function(ev)
          local name = vim.api.nvim_buf_get_name(ev.buf)
          if not vim.endswith(name, ".ipynb") then
            return
          end
          vim.defer_fn(function()
            if not vim.api.nvim_buf_is_valid(ev.buf) then
              return
            end
            if #vim.lsp.get_clients({ bufnr = ev.buf, name = "pyright" }) == 0 then
              -- nvim-lspconfig is lazy-loaded on BufReadPre, which never fires for a notebook
              -- read via jupytext's BufReadCmd, so no server is enabled. Load it, then re-fire
              -- FileType so vim.lsp.enable's autostart attaches pyright/ruff to this buffer.
              -- (:LspStart no longer exists in Neovim 0.12.)
              pcall(function()
                require("lazy").load({ plugins = { "nvim-lspconfig" } })
              end)
              vim.api.nvim_exec_autocmds("FileType", { buffer = ev.buf, modeline = false })
            end
          end, 300)
        end,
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
      -- Skip setup outside a real TTY (Cursor/IDE embeds, TERM=dumb) — otherwise
      -- image.nvim warns: "cannot query terminal size (non-terminal environment?)"
      if not supports_inline_images() then
        vim.g.molten_image_provider = "none"
        return
      end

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
    -- Remote plugin: its commands come from rplugin.vim, so it must be on the
    -- runtimepath at startup (lazy-loading by keys left the manifest empty).
    lazy = false,
    dependencies = { "3rd/image.nvim" },
    build = ":UpdateRemotePlugins",
    config = function()
      -- Self-heal: keep the kernel-side Markdown helper installed (copied from the dotfiles
      -- repo, which this config lives in) so a plain `git pull` is enough on any machine.
      pcall(function()
        local cfg = vim.fn.resolve(vim.fn.stdpath("config"))
        local src = vim.fs.normalize(cfg .. "/../../../install/ipython-nvim-markdown.py")
        local dst = vim.fn.expand("~/.ipython/profile_default/startup/10-nvim-markdown.py")
        if vim.uv.fs_stat(src) then
          local a = table.concat(vim.fn.readfile(src), "\n")
          local b = vim.uv.fs_stat(dst) and table.concat(vim.fn.readfile(dst), "\n") or nil
          if a ~= b then
            vim.fn.mkdir(vim.fn.fnamemodify(dst, ":h"), "p")
            vim.fn.writefile(vim.fn.readfile(src), dst)
          end
        end
      end)

      -- Self-heal: if the remote-plugin manifest lost molten, rebuild it once.
      vim.schedule(function()
        if vim.fn.exists(":MoltenInit") == 2 then
          return
        end
        local ok = pcall(vim.cmd, "UpdateRemotePlugins")
        if ok then
          vim.notify("Molten registered. Restart nvim once.", vim.log.levels.WARN, { title = "Jupyter" })
        end
      end)
    end,
    init = function()
      vim.g.python3_host_prog = vim.fn.expand("~/.local/share/nvim/molten-venv/bin/python")

      vim.g.molten_auto_open_output = true
      vim.g.molten_output_win_max_height = 50
      vim.g.molten_output_win_style = "minimal"
      vim.g.molten_wrap_output = true
      vim.g.molten_virt_text_output = false
      -- image.nvim config may flip this to "none" when not a usable TTY
      vim.g.molten_image_provider = "image.nvim"
    end,
    keys = {
      -- Top level
      { "<leader>jj", smart_init, desc = "Init kernel" },
      { "<leader>jl", ":MoltenEvaluateLine<CR>", desc = "Run line" },
      { "<leader>jv", ":<C-u>MoltenEvaluateVisual<CR>gv", mode = "v", desc = "Run selection" },
      { "<leader>je", ":MoltenEvaluateOperator<CR>", desc = "Run operator" },
      { "<leader>ja", function() run_all(false) end, desc = "Run all cells" },
      { "<leader>jc", function() run_all(true) end, desc = "Run this cell + all below" },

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
      { "<leader>jnr", ":MoltenReevaluateAll<CR>", desc = "Re-run evaluated cells" },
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

      -- Cells (like Jupyter's a / b / m / dd)
      { "<leader>jb", function() add_cell("below", "code") end, desc = "Code cell below" },
      { "<leader>jB", function() add_cell("above", "code") end, desc = "Code cell above" },
      { "<leader>jm", function() add_cell("below", "markdown") end, desc = "Markdown cell below" },
      { "<leader>jM", function() add_cell("above", "markdown") end, desc = "Markdown cell above" },
      { "<leader>jd", delete_cell, desc = "Delete cell" },
      { "<leader>js", function() require("notebook-navigator").split_cell() end, desc = "Split cell" },
      { "<leader>jJ", function() require("notebook-navigator").merge_cell("d") end, desc = "Merge with cell below" },
      { "<leader>jK", function() require("notebook-navigator").merge_cell("u") end, desc = "Merge with cell above" },
      { "<leader>jx", function() require("notebook-navigator").swap_cell("d") end, desc = "Move cell down" },
      { "<leader>jX", function() require("notebook-navigator").swap_cell("u") end, desc = "Move cell up" },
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

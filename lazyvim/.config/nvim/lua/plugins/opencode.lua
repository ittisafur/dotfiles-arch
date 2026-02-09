-- opencode.nvim - AI Assistant Integration
-- Integrates the opencode AI assistant with Neovim
-- https://github.com/NickvanDyke/opencode.nvim
-- Requires: opencode CLI - https://github.com/sst/opencode

return {
  -- ============================================================================
  -- snacks.nvim - Required dependency for opencode.nvim
  -- Provides input, picker, and terminal functionality
  -- ============================================================================
  {
    "folke/snacks.nvim",
    priority = 1000,
    lazy = false,
    ---@type snacks.Config
    opts = {
      -- Required for opencode.nvim
      input = { enabled = true },
      picker = { enabled = true },
      terminal = { enabled = true },
      -- Additional snacks features you might want
      bigfile = { enabled = true },
      notifier = { enabled = true },
      quickfile = { enabled = true },
      statuscolumn = { enabled = false },
      words = { enabled = true },
    },
  },

  -- ============================================================================
  -- opencode.nvim - AI Assistant
  -- ============================================================================
  {
    "NickvanDyke/opencode.nvim",
    dependencies = {
      "folke/snacks.nvim", opts = { input = {}, picker = {}, terminal = {} }
    },
    event = "VeryLazy",
    config = function()
      ---@type opencode.Opts
      vim.g.opencode_opts = {
        -- Provider configuration (auto-detects based on availability)
        -- Options: "snacks", "kitty", "wezterm", "tmux"
        provider = {
          enabled = "snacks", -- Use snacks.terminal by default
          snacks = {
            -- snacks.terminal options
          },
        },

        -- Context placeholders that can be used in prompts:
        -- @this       - Visual selection if any, else cursor position
        -- @buffer     - Current buffer
        -- @buffers    - Open buffers
        -- @visible    - Visible text
        -- @diagnostics - Current buffer diagnostics
        -- @quickfix   - Quickfix list
        -- @diff       - Git diff
        -- @grapple    - grapple.nvim tags (if installed)

        -- Built-in prompts (can be extended)
        prompts = {
          -- Default prompts included:
          -- diagnostics = "Explain @diagnostics"
          -- diff = "Review the following git diff for correctness and readability: @diff"
          -- document = "Add comments documenting @this"
          -- explain = "Explain @this and its context"
          -- fix = "Fix @diagnostics"
          -- optimize = "Optimize @this for performance and readability"
          -- review = "Review @this for correctness and readability"
          -- test = "Add tests for @this"
        },

        -- Ask input configuration
        ask = {
          -- History size for browsing recent asks with <Up>
          history_size = 50,
        },

        -- Events configuration
        events = {
          -- Automatically reload buffers when opencode edits them
          reload = true,
          -- Handle permission requests
          enabled = true
        },
      }

      -- Required for events.reload
      vim.o.autoread = true

      -- ========================================================================
      -- Keymaps
      -- ========================================================================

      local opencode = require("opencode")

      -- Main keymaps (using <leader>o prefix for opencode)
      vim.keymap.set({ "n", "x" }, "<leader>oa", function()
        opencode.ask("@this: ", { submit = false })
      end, { desc = "Ask opencode" })

      vim.keymap.set({ "n", "x" }, "<leader>oA", function()
        opencode.ask("@this: ", { submit = true })
      end, { desc = "Ask opencode (submit)" })

      vim.keymap.set({ "n", "x" }, "<leader>os", function()
        opencode.select()
      end, { desc = "Select opencode action…" })

      vim.keymap.set({ "n", "x" }, "<leader>op", function()
        opencode.prompt("@this")
      end, { desc = "Prompt opencode with context" })

      vim.keymap.set({ "n", "t" }, "<leader>oo", function()
        opencode.toggle()
      end, { desc = "Toggle opencode" })

      -- Quick prompts (common actions)
      vim.keymap.set({ "n", "x" }, "<leader>or", function()
        opencode.prompt("review")
      end, { desc = "Review code" })

      vim.keymap.set({ "n", "x" }, "<leader>oe", function()
        opencode.prompt("explain")
      end, { desc = "Explain code" })

      vim.keymap.set({ "n", "x" }, "<leader>of", function()
        opencode.prompt("fix")
      end, { desc = "Fix diagnostics" })

      vim.keymap.set({ "n", "x" }, "<leader>ot", function()
        opencode.prompt("test")
      end, { desc = "Add tests" })

      vim.keymap.set({ "n", "x" }, "<leader>od", function()
        opencode.prompt("document")
      end, { desc = "Document code" })

      vim.keymap.set({ "n", "x" }, "<leader>oO", function()
        opencode.prompt("optimize")
      end, { desc = "Optimize code" })

      -- Next.js specific prompts
      vim.keymap.set({ "n", "x" }, "<leader>onc", function()
        opencode.prompt("nextjs_component")
      end, { desc = "Review Next.js component" })

      vim.keymap.set({ "n", "x" }, "<leader>ons", function()
        opencode.prompt("nextjs_ssr")
      end, { desc = "Review SSR/SSG patterns" })

      vim.keymap.set({ "n", "x" }, "<leader>onh", function()
        opencode.prompt("react_hooks")
      end, { desc = "Review React hooks" })

      -- Session commands
      vim.keymap.set("n", "<leader>oSn", function()
        opencode.command("session.new")
      end, { desc = "New session" })

      vim.keymap.set("n", "<leader>oSl", function()
        opencode.command("session.list")
      end, { desc = "List sessions" })

      vim.keymap.set("n", "<leader>oSs", function()
        opencode.command("session.share")
      end, { desc = "Share session" })

      vim.keymap.set("n", "<leader>oSi", function()
        opencode.command("session.interrupt")
      end, { desc = "Interrupt session" })

      vim.keymap.set("n", "<leader>oSc", function()
        opencode.command("session.compact")
      end, { desc = "Compact session" })

      -- Navigation in opencode
      vim.keymap.set("n", "<C-S-u>", function()
        opencode.command("session.half.page.up")
      end, { desc = "opencode half page up" })

      vim.keymap.set("n", "<C-S-d>", function()
        opencode.command("session.half.page.down")
      end, { desc = "opencode half page down" })

      -- Alternative quick keymaps (Ctrl-based for fast access)
      -- Uncomment if you prefer these over the leader-based ones
      -- vim.keymap.set({ "n", "x" }, "<C-a>", function() opencode.ask("@this: ", { submit = true }) end, { desc = "Ask opencode" })
      -- vim.keymap.set({ "n", "x" }, "<C-x>", function() opencode.select() end, { desc = "Execute opencode action…" })
      -- vim.keymap.set({ "n", "t" }, "<C-.>", function() opencode.toggle() end, { desc = "Toggle opencode" })

      -- Handle opencode events (optional automation)
      vim.api.nvim_create_autocmd("User", {
        pattern = "OpencodeEvent:*",
        callback = function(args)
          ---@type opencode.cli.client.Event
          local event = args.data.event

          -- Notify when opencode finishes responding
          if event.type == "session.idle" then
            vim.notify("opencode: Ready", vim.log.levels.INFO, { title = "opencode" })
          end
        end,
      })
    end,
  },

  -- ============================================================================
  -- Which-key integration
  -- ============================================================================
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        { "<leader>o", group = "opencode", icon = "󰚩" },
        { "<leader>oS", group = "session" },
        { "<leader>on", group = "Next.js" },
      },
    },
  },

  -- ============================================================================
  -- Lualine integration (optional statusline component)
  -- ============================================================================
  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, opts)
      -- Add opencode statusline component
      table.insert(opts.sections.lualine_x, 1, {
        function()
          return require("opencode").statusline()
        end,
        cond = function()
          local ok, opencode = pcall(require, "opencode")
          return ok and opencode.is_connected and opencode.is_connected()
        end,
      })
    end,
  },
}

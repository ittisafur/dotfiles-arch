-- Debug Adapter Protocol (DAP) Configuration
-- Updated to use modern vscode-js-debug (not deprecated node-debug2)
-- Uses mason-nvim-dap for automatic adapter installation
--
-- TIP: Enable LazyVim's dap.core extra for keymaps: :LazyExtras -> search dap.core
-- Or add to lua/config/lazy.lua: { import = "lazyvim.plugins.extras.dap.core" }

return {
  -- ═══════════════════════════════════════════════════════════════════════════
  -- Mason DAP Integration (auto-installs debug adapters)
  -- ═══════════════════════════════════════════════════════════════════════════
  {
    "jay-babu/mason-nvim-dap.nvim",
    dependencies = { "mason.nvim", "mfussenegger/nvim-dap" },
    cmd = { "DapInstall", "DapUninstall" },
    opts = {
      automatic_installation = true,
      handlers = {}, -- Required! Uses default handlers
      ensure_installed = {
        -- JavaScript/TypeScript/Node (Microsoft's vscode-js-debug - THE standard)
        "js-debug-adapter",
        -- PHP with Xdebug (vscode-php-debug - THE standard)
        "php-debug-adapter",
        -- Python
        "debugpy",
        -- Go (Delve)
        "delve",
        -- Rust/C/C++
        "codelldb",
      },
    },
  },

  -- ═══════════════════════════════════════════════════════════════════════════
  -- nvim-dap Core
  -- ═══════════════════════════════════════════════════════════════════════════
  {
    "mfussenegger/nvim-dap",
    dependencies = {
      "jay-babu/mason-nvim-dap.nvim",
    },
    config = function()
      local dap = require("dap")

      -- ═══════════════════════════════════════════════════════════════════════
      -- JAVASCRIPT / TYPESCRIPT / NODE (vscode-js-debug via Mason)
      -- This is Microsoft's official debugger, same as VS Code uses
      -- Adapter type is "pwa-node" (not deprecated "node2")
      -- ═══════════════════════════════════════════════════════════════════════

      -- The adapter is auto-configured by mason-nvim-dap
      -- But we need to add our configurations:

      local js_filetypes = { "javascript", "typescript", "javascriptreact", "typescriptreact" }

      for _, ft in ipairs(js_filetypes) do
        dap.configurations[ft] = {
          -- Launch current file
          {
            type = "pwa-node",
            request = "launch",
            name = "Launch file",
            program = "${file}",
            cwd = "${workspaceFolder}",
            sourceMaps = true,
          },
          -- Attach to running Node process
          {
            type = "pwa-node",
            request = "attach",
            name = "Attach to process",
            processId = require("dap.utils").pick_process,
            cwd = "${workspaceFolder}",
            sourceMaps = true,
          },
          -- Launch with Chrome (for frontend)
          {
            type = "pwa-chrome",
            request = "launch",
            name = "Launch Chrome (localhost:3000)",
            url = "http://localhost:3000",
            webRoot = "${workspaceFolder}",
            sourceMaps = true,
          },
        }
      end

      -- TypeScript-specific: ts-node debugging
      table.insert(dap.configurations.typescript, {
        type = "pwa-node",
        request = "launch",
        name = "Launch ts-node",
        runtimeExecutable = "node",
        runtimeArgs = { "-r", "ts-node/register" },
        program = "${file}",
        cwd = "${workspaceFolder}",
        sourceMaps = true,
        resolveSourceMapLocations = {
          "${workspaceFolder}/dist/**/*.js",
          "${workspaceFolder}/**",
          "!**/node_modules/**",
        },
      })

      -- Jest debugging
      table.insert(dap.configurations.javascript, {
        type = "pwa-node",
        request = "launch",
        name = "Debug Jest Tests",
        runtimeExecutable = "node",
        runtimeArgs = { "./node_modules/jest/bin/jest.js", "--runInBand" },
        rootPath = "${workspaceFolder}",
        cwd = "${workspaceFolder}",
        console = "integratedTerminal",
        internalConsoleOptions = "neverOpen",
      })

      -- ═══════════════════════════════════════════════════════════════════════
      -- NEXT.JS DEBUGGING & PROFILING
      -- For components in src/components directory
      -- ═══════════════════════════════════════════════════════════════════════

      -- Next.js: Debug dev server (server-side)
      table.insert(dap.configurations.typescript, {
        type = "pwa-node",
        request = "launch",
        name = "Next.js: Debug Server",
        runtimeExecutable = "npm",
        runtimeArgs = { "run", "dev" },
        cwd = "${workspaceFolder}",
        sourceMaps = true,
        protocol = "inspector",
        console = "integratedTerminal",
        serverReadyAction = {
          pattern = "started server on .+, url: (https?://.+)",
          uriFormat = "%s",
          action = "debugWithChrome",
        },
      })

      -- Next.js: Debug with Chrome (client-side components)
      table.insert(dap.configurations.typescriptreact, {
        type = "pwa-chrome",
        request = "launch",
        name = "Next.js: Debug in Chrome",
        url = "http://localhost:3000",
        webRoot = "${workspaceFolder}",
        sourceMaps = true,
        sourceMapPathOverrides = {
          ["webpack://_N_E/*"] = "${webRoot}/*",
          ["webpack:///*"] = "*",
          ["webpack:///./~/*"] = "${webRoot}/node_modules/*",
        },
      })

      -- Next.js: Profile Components in Chrome
      table.insert(dap.configurations.typescriptreact, {
        type = "pwa-chrome",
        request = "launch",
        name = "Next.js: Profile Components (Chrome)",
        url = "http://localhost:3000",
        webRoot = "${workspaceFolder}",
        sourceMaps = true,
        -- Enable profiling
        trace = true,
        -- Source map overrides for Next.js
        sourceMapPathOverrides = {
          ["webpack://_N_E/*"] = "${webRoot}/*",
          ["webpack:///*"] = "*",
          ["webpack:///./~/*"] = "${webRoot}/node_modules/*",
        },
        -- Chrome DevTools settings for profiling
        runtimeArgs = {
          "--auto-open-devtools-for-tabs",
          "--enable-precise-memory-info",
          "--js-flags=--expose-gc",
        },
      })

      -- Next.js: Attach to running Chrome instance (for profiling)
      table.insert(dap.configurations.typescriptreact, {
        type = "pwa-chrome",
        request = "attach",
        name = "Next.js: Attach to Chrome (Profile)",
        port = 9222, -- Chrome must be started with: --remote-debugging-port=9222
        webRoot = "${workspaceFolder}",
        sourceMaps = true,
        sourceMapPathOverrides = {
          ["webpack://_N_E/*"] = "${webRoot}/*",
          ["webpack:///*"] = "*",
        },
      })

      -- Next.js: Debug specific component file
      table.insert(dap.configurations.typescriptreact, {
        type = "pwa-chrome",
        request = "launch",
        name = "Next.js: Debug Current Component",
        url = function()
          -- Extract component path to create URL
          local file = vim.fn.expand("%:p")
          local relative = vim.fn.fnamemodify(file, ":~:.")

          -- If it's in src/components, suggest a test page
          if relative:match("^src/components") then
            local component_name = vim.fn.expand("%:t:r")
            vim.notify(
              "💡 Debugging component: " .. component_name .. "\nMake sure you have a page that renders this component.",
              vim.log.levels.INFO
            )
          end

          return vim.fn.input("URL to debug: ", "http://localhost:3000/")
        end,
        webRoot = "${workspaceFolder}",
        sourceMaps = true,
        sourceMapPathOverrides = {
          ["webpack://_N_E/*"] = "${webRoot}/*",
          ["webpack:///*"] = "*",
        },
      })

      -- Next.js: Debug with Node inspector (SSR/API routes)
      table.insert(dap.configurations.typescript, {
        type = "pwa-node",
        request = "attach",
        name = "Next.js: Attach to Node (SSR)",
        port = 9229,
        cwd = "${workspaceFolder}",
        sourceMaps = true,
        resolveSourceMapLocations = {
          "${workspaceFolder}/**",
          "!**/node_modules/**",
        },
        skipFiles = { "<node_internals>/**", "**/node_modules/**" },
      })

      -- Next.js: Full-stack debugging (launches both server and client debuggers)
      table.insert(dap.configurations.typescript, {
        type = "pwa-node",
        request = "launch",
        name = "Next.js: Full-stack Debug",
        runtimeExecutable = "node",
        runtimeArgs = { "--inspect", "./node_modules/.bin/next", "dev" },
        cwd = "${workspaceFolder}",
        sourceMaps = true,
        console = "integratedTerminal",
        serverReadyAction = {
          pattern = "started server on .+, url: (https?://.+)",
          uriFormat = "%s",
          action = "debugWithChrome",
        },
      })

      -- Vitest debugging (for Next.js component tests)
      table.insert(dap.configurations.typescriptreact, {
        type = "pwa-node",
        request = "launch",
        name = "Vitest: Debug Tests",
        runtimeExecutable = "npx",
        runtimeArgs = { "vitest", "run", "--reporter=verbose", "--no-coverage" },
        cwd = "${workspaceFolder}",
        console = "integratedTerminal",
        sourceMaps = true,
      })

      -- Vitest: Debug single test file
      table.insert(dap.configurations.typescriptreact, {
        type = "pwa-node",
        request = "launch",
        name = "Vitest: Debug Current File",
        runtimeExecutable = "npx",
        runtimeArgs = function()
          return { "vitest", "run", vim.fn.expand("%:p"), "--reporter=verbose" }
        end,
        cwd = "${workspaceFolder}",
        console = "integratedTerminal",
        sourceMaps = true,
      })

      -- ═══════════════════════════════════════════════════════════════════════
      -- PHP (vscode-php-debug via Mason)
      -- Requires Xdebug 3 installed and configured (port 9003)
      -- ═══════════════════════════════════════════════════════════════════════

      dap.configurations.php = {
        -- Listen for Xdebug connections (most common)
        {
          type = "php",
          request = "launch",
          name = "Listen for Xdebug",
          port = 9003,
        },
        -- Run current PHP script
        {
          type = "php",
          request = "launch",
          name = "Run current script",
          port = 9003,
          cwd = "${fileDirname}",
          program = "${file}",
          runtimeExecutable = "php",
        },
        -- Docker setup (adjust pathMappings for your setup)
        {
          type = "php",
          request = "launch",
          name = "Listen for Xdebug (Docker)",
          port = 9003,
          pathMappings = {
            ["/var/www/html"] = "${workspaceFolder}",
          },
        },
        -- Laravel Sail
        {
          type = "php",
          request = "launch",
          name = "Listen for Xdebug (Laravel Sail)",
          port = 9003,
          pathMappings = {
            ["/var/www/html"] = "${workspaceFolder}",
          },
        },
      }

      -- ═══════════════════════════════════════════════════════════════════════
      -- PYTHON (debugpy via Mason)
      -- ═══════════════════════════════════════════════════════════════════════

      dap.configurations.python = {
        {
          type = "python",
          request = "launch",
          name = "Launch file",
          program = "${file}",
          pythonPath = function()
            local cwd = vim.fn.getcwd()
            if vim.fn.executable(cwd .. "/venv/bin/python") == 1 then
              return cwd .. "/venv/bin/python"
            elseif vim.fn.executable(cwd .. "/.venv/bin/python") == 1 then
              return cwd .. "/.venv/bin/python"
            else
              return "python3"
            end
          end,
        },
        {
          type = "python",
          request = "launch",
          name = "Launch Django",
          program = "${workspaceFolder}/manage.py",
          args = { "runserver", "--noreload" },
          django = true,
        },
      }

      -- ═══════════════════════════════════════════════════════════════════════
      -- GO (Delve via Mason)
      -- ═══════════════════════════════════════════════════════════════════════

      dap.configurations.go = {
        {
          type = "delve",
          name = "Launch file",
          request = "launch",
          program = "${file}",
        },
        {
          type = "delve",
          name = "Launch package",
          request = "launch",
          program = "${workspaceFolder}",
        },
        {
          type = "delve",
          name = "Debug test",
          request = "launch",
          mode = "test",
          program = "${file}",
        },
        {
          type = "delve",
          name = "Attach to process",
          request = "attach",
          mode = "local",
          processId = require("dap.utils").pick_process,
        },
      }

      -- ═══════════════════════════════════════════════════════════════════════
      -- RUST / C / C++ (CodeLLDB via Mason)
      -- ═══════════════════════════════════════════════════════════════════════

      dap.configurations.rust = {
        {
          name = "Launch",
          type = "codelldb",
          request = "launch",
          program = function()
            return vim.fn.input("Path to executable: ", vim.fn.getcwd() .. "/target/debug/", "file")
          end,
          cwd = "${workspaceFolder}",
          stopOnEntry = false,
        },
        {
          name = "Launch (Cargo build first)",
          type = "codelldb",
          request = "launch",
          program = function()
            vim.fn.system("cargo build")
            return vim.fn.input("Path to executable: ", vim.fn.getcwd() .. "/target/debug/", "file")
          end,
          cwd = "${workspaceFolder}",
          stopOnEntry = false,
        },
      }

      dap.configurations.c = dap.configurations.rust
      dap.configurations.cpp = dap.configurations.rust

      -- ═══════════════════════════════════════════════════════════════════════
      -- DAP Signs (visual indicators)
      -- ═══════════════════════════════════════════════════════════════════════

      vim.fn.sign_define("DapBreakpoint", {
        text = "",
        texthl = "DapBreakpoint",
        linehl = "",
        numhl = "",
      })
      vim.fn.sign_define("DapBreakpointCondition", {
        text = "",
        texthl = "DapBreakpointCondition",
        linehl = "",
        numhl = "",
      })
      vim.fn.sign_define("DapLogPoint", {
        text = "",
        texthl = "DapLogPoint",
        linehl = "",
        numhl = "",
      })
      vim.fn.sign_define("DapStopped", {
        text = "",
        texthl = "DapStopped",
        linehl = "DapStoppedLine",
        numhl = "",
      })
      vim.fn.sign_define("DapBreakpointRejected", {
        text = "",
        texthl = "DapBreakpointRejected",
        linehl = "",
        numhl = "",
      })

      -- Highlight for stopped line
      vim.api.nvim_set_hl(0, "DapStoppedLine", { default = true, link = "Visual" })

      -- ═══════════════════════════════════════════════════════════════════════
      -- VSCode launch.json support
      -- ═══════════════════════════════════════════════════════════════════════

      local vscode = require("dap.ext.vscode")
      local json = require("plenary.json")
      vscode.json_decode = function(str)
        return vim.json.decode(json.json_strip_comments(str))
      end
    end,
  },

  -- ═══════════════════════════════════════════════════════════════════════════
  -- DAP UI (requires nvim-nio!)
  -- ═══════════════════════════════════════════════════════════════════════════
  {
    "rcarriga/nvim-dap-ui",
    dependencies = {
      "mfussenegger/nvim-dap",
      "nvim-neotest/nvim-nio", -- Required dependency!
    },
    -- These keys ADD to LazyVim's defaults (don't override)
    keys = {
      { "<leader>du", function() require("dapui").toggle({}) end, desc = "Toggle DAP UI" },
      { "<leader>de", function() require("dapui").eval() end,     desc = "Eval",         mode = { "n", "v" } },
    },
    config = function()
      local dap, dapui = require("dap"), require("dapui")

      dapui.setup({
        icons = { expanded = "▾", collapsed = "▸", current_frame = "▸" },
        mappings = {
          expand = { "<CR>", "<2-LeftMouse>" },
          open = "o",
          remove = "d",
          edit = "e",
          repl = "r",
          toggle = "t",
        },
        layouts = {
          {
            elements = {
              { id = "scopes",      size = 0.25 },
              { id = "breakpoints", size = 0.25 },
              { id = "stacks",      size = 0.25 },
              { id = "watches",     size = 0.25 },
            },
            size = 40,
            position = "left",
          },
          {
            elements = {
              { id = "repl",    size = 0.5 },
              { id = "console", size = 0.5 },
            },
            size = 10,
            position = "bottom",
          },
        },
      })

      -- Auto open/close DAP UI
      dap.listeners.after.event_initialized["dapui_config"] = function()
        dapui.open({})
      end
      dap.listeners.before.event_terminated["dapui_config"] = function()
        dapui.close({})
      end
      dap.listeners.before.event_exited["dapui_config"] = function()
        dapui.close({})
      end
    end,
  },

  -- ═══════════════════════════════════════════════════════════════════════════
  -- DAP Virtual Text (shows variable values inline)
  -- ═══════════════════════════════════════════════════════════════════════════
  {
    "theHamsta/nvim-dap-virtual-text",
    dependencies = { "mfussenegger/nvim-dap", "nvim-treesitter/nvim-treesitter" },
    opts = {
      enabled = true,
      enabled_commands = true,
      highlight_changed_variables = true,
      highlight_new_as_changed = false,
      show_stop_reason = true,
      commented = false,
      virt_text_pos = "eol",
    },
  },

  -- ═══════════════════════════════════════════════════════════════════════════
  -- nvim-nio (required by nvim-dap-ui)
  -- ═══════════════════════════════════════════════════════════════════════════
  { "nvim-neotest/nvim-nio" },
}

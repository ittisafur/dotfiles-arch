return {
  -- ============================================================================
  -- Mason: Ensure LSP Servers are Installed
  -- ============================================================================
  {
    "mason-org/mason.nvim",
    opts = {
      ensure_installed = {
        -- Language Servers
        "lua-language-server",
        "rust-analyzer",
        "vtsls",
        "tailwindcss-language-server",
        "graphql-language-service-cli",
        "pyright",
        "marksman",
        "intelephense",
        "emmet-ls",
        "html-lsp",
        "css-lsp",
        "json-lsp",
        "yaml-language-server",
        "eslint-lsp",
        "solidity-ls",
        "gopls",
        "jdtls",
        "bash-language-server",
        -- terraform-ls / tflint come from the lazyvim terraform extra (lazyvim.json)

        -- Formatters (rustfmt via rustup — not in mason registry)
        "prettier",
        "black",
        "stylua",
        "shfmt",
        "phpcbf",
        "beautysh",
        "clang-format",
        "dockerfmt",

        -- Linters
        "eslint_d",
        "ruff",
        "shellcheck",

        -- Other tools installed via Mason (2026-11-16)
        "ast-grep",
        "badness",
        "markdown-toc",
        "markdownlint-cli2",
        "dbt",
        "shopify-cli",
      },
    },
  },

  -- ============================================================================
  -- LSP Server Configuration
  -- ============================================================================
  {
    "neovim/nvim-lspconfig",
    opts = {
      servers = {
        -- ----------------------------------------------------------------
        -- Rust Analyzer (from lua/user/servers/rust.lua)
        -- ----------------------------------------------------------------
        rust_analyzer = {
          settings = {
            ["rust-analyzer"] = {
              cargo = {
                allFeatures = true,
                loadOutDirsFromCheck = true,
              },
              checkOnSave = {
                command = "clippy",
              },
              procMacro = {
                enable = true,
              },
            },
          },
        },

        -- ----------------------------------------------------------------
        -- TailwindCSS (from lua/user/servers/tailwindcss.lua)
        -- ----------------------------------------------------------------
        tailwindcss = {
          filetypes = {
            "html",
            "css",
            "scss",
            "javascript",
            "javascriptreact",
            "typescript",
            "typescriptreact",
            "vue",
            "svelte",
            "astro",
            "mdx",
          },
          root_dir = function(fname)
            local util = require("lspconfig.util")
            return util.root_pattern(
              "tailwind.config.js",
              "tailwind.config.cjs",
              "tailwind.config.mjs",
              "tailwind.config.ts",
              "postcss.config.js",
              "postcss.config.cjs",
              "package.json"
            )(fname)
          end,
        },

        -- ----------------------------------------------------------------
        -- GraphQL (from lua/user/servers/graphql.lua)
        -- ----------------------------------------------------------------
        graphql = {
          filetypes = {
            "graphql",
            "javascript",
            "javascriptreact",
            "typescript",
            "typescriptreact",
          },
        },

        -- ----------------------------------------------------------------
        -- Marksman for Markdown (from lua/user/servers/markdown.lua)
        -- ----------------------------------------------------------------
        marksman = {
          filetypes = { "markdown", "md", "mdx" },
        },

        -- ----------------------------------------------------------------
        -- Emmet (from lua/plug-settings/emmet.lua)
        -- ----------------------------------------------------------------
        emmet_ls = {
          filetypes = {
            "gohtml",
            "html",
            "postcss",
            "css",
            "sass",
            "scss",
            "less",
            "svelte",
            "vue",
            "javascript",
            "typescript",
            "typescriptreact",
            "javascriptreact",
            "php",
          },
        },

        -- ----------------------------------------------------------------
        -- TypeScript/JavaScript (vtsls - LazyVim v12+ default)
        -- vtsls wraps VS Code's TypeScript extension for better features
        -- ----------------------------------------------------------------
        vtsls = {
          filetypes = {
            "javascript",
            "javascriptreact",
            "javascript.jsx",
            "typescript",
            "typescriptreact",
            "typescript.tsx",
          },
          settings = {
            complete_function_calls = true,
            vtsls = {
              enableMoveToFileCodeAction = true,
              autoUseWorkspaceTsdk = true,
              experimental = {
                completion = {
                  enableServerSideFuzzyMatch = true,
                },
              },
            },
            typescript = {
              updateImportsOnFileMove = { enabled = "always" },
              suggest = {
                completeFunctionCalls = true,
              },
              inlayHints = {
                enumMemberValues = { enabled = true },
                functionLikeReturnTypes = { enabled = true },
                parameterNames = { enabled = "literals" },
                parameterTypes = { enabled = true },
                propertyDeclarationTypes = { enabled = true },
                variableTypes = { enabled = false },
              },
            },
            javascript = {
              updateImportsOnFileMove = { enabled = "always" },
              suggest = {
                completeFunctionCalls = true,
              },
              inlayHints = {
                enumMemberValues = { enabled = true },
                functionLikeReturnTypes = { enabled = true },
                parameterNames = { enabled = "literals" },
                parameterTypes = { enabled = true },
                propertyDeclarationTypes = { enabled = true },
                variableTypes = { enabled = false },
              },
            },
          },
        },

        -- ----------------------------------------------------------------
        -- PHP (Intelephense)
        -- ----------------------------------------------------------------
        intelephense = {
          filetypes = { "php" },
        },

        -- ----------------------------------------------------------------
        -- Python — prefer project .venv (uv/poetry/pip) when present
        -- ----------------------------------------------------------------
        pyright = {
          settings = {
            python = {
              analysis = {
                autoImportCompletions = true,
                autoSearchPaths = true,
                useLibraryCodeForTypes = true,
                diagnosticMode = "workspace",
                typeCheckingMode = "basic",
              },
            },
          },
          -- Neovim 0.12 copies `settings` into the client before before_init runs, so changing
          -- config.settings there never reaches pyright. Patch the live client instead and tell
          -- the server. Pyright's LSP settings only know python.pythonPath / python.venvPath
          -- (`venv` is a pyrightconfig/pyproject-only key), so point pythonPath at the project's
          -- venv. Projects with [tool.pyright] venv in pyproject.toml work either way.
          on_init = function(client)
            local root = vim.fs.normalize(client.root_dir or client.config.root_dir or vim.fn.getcwd())
            local venv_python = root .. "/.venv/bin/python"
            if vim.uv.fs_stat(venv_python) then
              client.settings = vim.tbl_deep_extend("force", client.settings or {}, {
                python = { pythonPath = venv_python },
              })
              client:notify("workspace/didChangeConfiguration", { settings = client.settings })
            end
          end,
        },

        -- ----------------------------------------------------------------
        -- Go
        -- ----------------------------------------------------------------
        gopls = {},

        -- ----------------------------------------------------------------
        -- Bash (bash-language-server, installed via Mason)
        -- ----------------------------------------------------------------
        bashls = {},

        -- ----------------------------------------------------------------
        -- Lua
        -- ----------------------------------------------------------------
        lua_ls = {
          settings = {
            Lua = {
              runtime = { version = "LuaJIT" },
              diagnostics = { globals = { "vim" } },
              workspace = {
                library = vim.api.nvim_get_runtime_file("", true),
                checkThirdParty = false,
              },
              telemetry = { enable = false },
            },
          },
        },
      },
    },
  },
}

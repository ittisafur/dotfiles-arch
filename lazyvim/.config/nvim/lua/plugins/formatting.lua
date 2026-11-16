return {
  -- Conform.nvim (replaces null-ls for formatting)
  {
    "stevearc/conform.nvim",
    opts = {
      formatters_by_ft = {
        -- JavaScript/TypeScript (from your ftplugin configs)
        javascript = { "prettier" },
        javascriptreact = { "prettier" },
        typescript = { "prettier" },
        typescriptreact = { "prettier" },
        vue = { "prettier" },

        -- Python (from ftplugin/python.lua)
        python = { "black" },

        -- PHP (from ftplugin/php.lua)
        php = { "phpcbf", "prettier" },

        -- Solidity (from ftplugin/solidity.lua)
        solidity = { "prettier" },

        -- Markdown
        markdown = { "prettier" },

        -- HTML/CSS
        html = { "prettier" },
        css = { "prettier" },
        scss = { "prettier" },

        -- JSON/YAML
        json = { "prettier" },
        yaml = { "prettier" },

        -- Shell: sh/bash use LazyVim's default shfmt; shfmt cannot format zsh, beautysh can
        zsh = { "beautysh" },

        -- Docker (dockerfmt: actively maintained, v1.0.0)
        dockerfile = { "dockerfmt" },

        -- C/C++ (clang-format from LLVM)
        c = { "clang-format" },
        cpp = { "clang-format" },
      },
    },
  },

  -- nvim-lint (replaces null-ls for linting)
  {
    "mfussenegger/nvim-lint",
    opts = {
      linters_by_ft = {
        javascript = { "eslint_d" },
        javascriptreact = { "eslint_d" },
        typescript = { "eslint_d" },
        typescriptreact = { "eslint_d" },
        vue = { "eslint_d" },
        python = { "flake8" },
      },
    },
  },
}

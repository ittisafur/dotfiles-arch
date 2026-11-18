return {
  {
    "nvim-treesitter/nvim-treesitter",
    opts = {
      ensure_installed = {
        -- From your config
        "bash", "html", "css", "scss", "graphql",
        "javascript", "typescript", "tsx", "vue", "svelte",
        "json", "jsdoc", "lua", "python", "regex",
        "rust", "yaml", "php", "solidity", "java", "go",
        "dart", "markdown", "dockerfile", "comment",
        "todotxt", "dot", "make", "http", "rasi",
        "markdown_inline", "latex",
        -- LazyVim defaults / extras, listed so the installed set is recorded here
        "c", "diff", "luadoc", "luap", "printf", "query", "toml", "vim", "vimdoc",
        "xml", "dtd", "hcl", "terraform", "php_only"
      },
      highlight = {
        enable = true,
        additional_vim_regex_highlighting = false,
      },
    },
  },

  -- Rainbow parentheses (you had nvim-ts-rainbow)
  {
    "HiPhish/rainbow-delimiters.nvim",
  },
}

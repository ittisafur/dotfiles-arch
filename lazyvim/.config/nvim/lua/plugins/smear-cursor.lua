return {
  {
    "sphamba/smear-cursor.nvim",
    cond = function()
      return not vim.g.neovide
    end,
    event = "VeryLazy",
    opts = {},
  },
}

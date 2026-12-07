-- agentic.nvim — ACP chat. Cursor goes through agent-wayland; Codex stays a separate provider.
-- https://github.com/carlos-algms/agentic.nvim

return {
  {
    "carlos-algms/agentic.nvim",
    cond = vim.fn.has("nvim-0.11") == 1,
    lazy = true,
    ---@type agentic.PartialUserConfig
    opts = function()
      local codex = {
        command = "codex-acp",
      }
      local codex_path = vim.fn.exepath("codex")
      if codex_path ~= "" then
        codex.env = { CODEX_PATH = codex_path }
      end

      return {
        provider = "cursor-acp",
        acp_providers = {
          ["cursor-acp"] = {
            command = "agent-wayland",
            args = { "acp" },
          },
          ["codex-acp"] = codex,
        },
      }
    end,
    keys = {
      {
        "<leader>aa",
        function()
          require("agentic").toggle()
        end,
        mode = { "n", "v" },
        desc = "Toggle Cursor agent",
      },
      {
        "<leader>as",
        function()
          require("agentic").add_selection_or_file_to_context()
        end,
        mode = { "n", "v" },
        desc = "Add file or selection",
      },
      {
        "<leader>an",
        function()
          require("agentic").new_session()
        end,
        mode = "n",
        desc = "New agent session",
      },
      {
        "<leader>ay",
        function()
          require("agentic").new_session({ provider = "codex-acp" })
        end,
        mode = "n",
        desc = "New Codex session",
      },
    },
  },

  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        { "<leader>a", group = "agent" },
      },
    },
  },
}

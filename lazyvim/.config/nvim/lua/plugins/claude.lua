-- floating-claude.nvim — Claude Code in a float, with claudecode.nvim set up by this plugin.
-- https://github.com/hebercosfer/floating-claude.nvim
-- Default keys live under <leader>a; drop them so they do not take Cursor's maps.

local trees = { "NvimTree", "neo-tree", "oil", "minifiles", "netrw", "snacks_picker_list" }

local claude_keys = {
  { "<leader>ac", false },
  { "<leader>af", false },
  { "<leader>ar", false },
  { "<leader>aC", false },
  { "<leader>am", false },
  { "<leader>ab", false },
  { "<leader>as", false, mode = "v" },
  { "<leader>as", false, ft = trees },
  { "<leader>aa", false },
  { "<leader>ad", false },

  { "<leader>Cc", "<cmd>ClaudeCode<cr>", desc = "Toggle Claude" },
  { "<leader>Cf", "<cmd>ClaudeCodeFocus<cr>", desc = "Focus Claude" },
  { "<leader>Cr", "<cmd>ClaudeCode --resume<cr>", desc = "Resume Claude" },
  { "<leader>CC", "<cmd>ClaudeCode --continue<cr>", desc = "Continue Claude" },
  { "<leader>Cm", "<cmd>ClaudeCodeSelectModel<cr>", desc = "Select Claude model" },
  { "<leader>Cb", "<cmd>ClaudeCodeAdd %<cr>", desc = "Add buffer" },
  { "<leader>Cs", "<cmd>ClaudeCodeSend<cr>", mode = "v", desc = "Send selection" },
  { "<leader>Cs", "<cmd>ClaudeCodeTreeAdd<cr>", ft = trees, desc = "Add file" },
  { "<leader>Ca", "<cmd>ClaudeCodeDiffAccept<cr>", desc = "Accept diff" },
  { "<leader>Cd", "<cmd>ClaudeCodeDiffDeny<cr>", desc = "Deny diff" },
}

local lazy_keys = {}
for _, key in ipairs(claude_keys) do
  if key[2] ~= false then
    lazy_keys[#lazy_keys + 1] = key
  end
end

return {
  {
    "hebercosfer/floating-claude.nvim",
    dependencies = { "coder/claudecode.nvim" },
    lazy = true,
    cmd = {
      "ClaudeCode",
      "ClaudeCodeFocus",
      "ClaudeCodeSelectModel",
      "ClaudeCodeAdd",
      "ClaudeCodeSend",
      "ClaudeCodeTreeAdd",
      "ClaudeCodeDiffAccept",
      "ClaudeCodeDiffDeny",
    },
    keys = lazy_keys,
    opts = {
      keys = claude_keys,
      -- Plugin defaults also bind <leader>aq and <leader>ae. false keeps them off the agent prefix.
      keymaps = { hide = false, events = false },
      claudecode = {
        -- Binary name only. The plugin may exec this without a shell, so no alias and no flags.
        terminal_cmd = "claude",
      },
    },
  },

  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        { "<leader>C", group = "claude" },
      },
    },
  },
}

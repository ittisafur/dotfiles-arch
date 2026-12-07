-- pi2.nvim — coding agent on the pi CLI. Global <space>ap is off; toggle is <leader>pp.
-- https://github.com/zgs225/pi2.nvim

local pi_commands = {
  "Pi",
  "PiNewTab",
  "PiContinue",
  "PiResume",
  "PiToggleChat",
  "PiToggleLayout",
  "PiAbort",
  "PiAbortBash",
  "PiSteeringMode",
  "PiFollowUpMode",
  "PiStop",
  "PiAttention",
  "PiNewSession",
  "PiTree",
  "PiFork",
  "PiClone",
  "PiSessions",
  "PiSessionsSync",
  "PiTasks",
  "PiSessionStats",
  "PiDiff",
  "PiToggleThinking",
  "PiToggleStartupDetails",
  "PiCycleThinking",
  "PiSelectThinking",
  "PiCycleModel",
  "PiSelectModel",
  "PiSelectModelAll",
  "PiSendMention",
  "PiAttachImage",
  "PiPasteImage",
  "PiCompact",
  "PiCompactAbort",
  "PiCompactRetry",
  "PiCompactions",
  "PiCopy",
  "PiToggleAutoCompaction",
  "PiSessionName",
  "PiToggleDebug",
  "PiSubNew",
  "PiSubSwitch",
  "PiSubParent",
  "PiSubClose",
  "PiSubView",
  "PiTodo",
}

return {
  {
    "zgs225/pi2.nvim",
    dependencies = { "MeanderingProgrammer/render-markdown.nvim" },
    lazy = true,
    cmd = pi_commands,
    keys = {
      {
        "<leader>pp",
        function()
          if vim.fn.executable("pi") == 0 then
            vim.notify("pi is not installed", vim.log.levels.WARN)
            return
          end
          vim.cmd.Pi()
        end,
        desc = "Toggle Pi",
      },
    },
    opts = {
      keymaps = { global = false },
    },
  },

  -- <leader>p is not a which-key group in lua/plugins or lua/config.
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        { "<leader>p", group = "pi" },
      },
    },
  },
}

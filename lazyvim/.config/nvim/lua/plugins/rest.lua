-- rest.nvim - HTTP Client for Neovim
-- A fast, powerful, extensible and asynchronous HTTP client
-- https://github.com/rest-nvim/rest.nvim

return {
  {
    "rest-nvim/rest.nvim",
    ft = "http",
    -- mimetypes/xml2lua live in lazy's luarocks tree; make them requirable before
    -- plugin/rest-nvim.lua runs its dependency check (otherwise: "Dependency not found" warnings).
    init = function()
      local tree = vim.fn.stdpath("data") .. "/lazy-rocks/rest.nvim"
      package.path = table.concat({
        tree .. "/share/lua/5.1/?.lua",
        tree .. "/share/lua/5.1/?/init.lua",
        package.path,
      }, ";")
      package.cpath = tree .. "/lib/lua/5.1/?.so;" .. package.cpath
    end,
    dependencies = {
      {
        "nvim-treesitter/nvim-treesitter",
        opts = function(_, opts)
          opts.ensure_installed = opts.ensure_installed or {}
          table.insert(opts.ensure_installed, "http")
        end,
      },
      -- Optional UX dep; without it rest.nvim errors on first source about progress messages.
      { "j-hui/fidget.nvim", opts = {} },
    },
    config = function()
      -- Configuration via vim.g.rest_nvim (no setup() needed)
      ---@type rest.Opts
      vim.g.rest_nvim = {
        -- Custom dynamic variables (can be used in .http files as {{$variableName}})
        custom_dynamic_variables = {
          -- Example: {{$timestamp}} returns current Unix timestamp
          timestamp = function()
            return tostring(os.time())
          end,
          -- Example: {{$uuid}} returns a random UUID
          uuid = function()
            local template = "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx"
            return string.gsub(template, "[xy]", function(c)
              local v = (c == "x") and math.random(0, 0xf) or math.random(8, 0xb)
              return string.format("%x", v)
            end)
          end,
          -- Example: {{$randomInt}} returns random integer 1-1000
          randomInt = function()
            return tostring(math.random(1, 1000))
          end,
        },

        request = {
          skip_ssl_verification = false,
          hooks = {
            encode_url = true,
            user_agent = "rest.nvim",
            set_content_type = true,
          },
        },

        response = {
          hooks = {
            decode_url = true,
            format = true, -- Format response body using gq
          },
        },

        clients = {
          curl = {
            statistics = {
              { id = "time_total",     winbar = "take",  title = "Time taken" },
              { id = "size_download",  winbar = "size",  title = "Download size" },
              { id = "speed_download", winbar = "speed", title = "Download speed" },
            },
            opts = {
              set_compressed = false,
            },
          },
        },

        cookies = {
          enable = true,
          path = vim.fs.joinpath(vim.fn.stdpath("data") --[[@as string]], "rest-nvim.cookies"),
        },

        env = {
          enable = true,
          pattern = ".*%.env.*", -- Match .env, .env.local, .env.development, etc.
        },

        ui = {
          winbar = true,
          keybinds = {
            prev = "H",
            next = "L",
          },
        },

        highlight = {
          enable = true,
          timeout = 750,
        },
      }
    end,

    -- Keymaps for rest.nvim
    keys = {
      { "<leader>rr", "<cmd>Rest run<cr>",        desc = "Run request under cursor", ft = "http" },
      { "<leader>rl", "<cmd>Rest run last<cr>",   desc = "Run last request",         ft = "http" },
      { "<leader>ro", "<cmd>Rest open<cr>",       desc = "Open result pane",         ft = "http" },
      { "<leader>re", "<cmd>Rest env select<cr>", desc = "Select env file",          ft = "http" },
      { "<leader>rs", "<cmd>Rest env show<cr>",   desc = "Show current env",         ft = "http" },
      { "<leader>rc", "<cmd>Rest cookies<cr>",    desc = "Edit cookies",             ft = "http" },
    },
  },

  -- Which-key integration for rest.nvim
  {
    "folke/which-key.nvim",
    optional = true,
    opts = {
      spec = {
        { "<leader>r", group = "rest", icon = "󰖟", mode = "n" },
      },
    },
  },

  -- Lualine component (optional)
  {
    "nvim-lualine/lualine.nvim",
    optional = true,
    opts = function(_, opts)
      -- Add rest.nvim component to show current env file
      table.insert(opts.sections.lualine_x, {
        "rest",
        icon = "󰖟",
        color = { fg = "#428890" },
      })
    end,
  },

  -- Telescope extension for env file selection
  {
    "nvim-telescope/telescope.nvim",
    optional = true,
    opts = function()
      -- Load the rest extension after telescope is loaded
      vim.api.nvim_create_autocmd("User", {
        pattern = "TelescopeLoaded",
        once = true,
        callback = function()
          pcall(require("telescope").load_extension, "rest")
        end,
      })
    end,
    keys = {
      {
        "<leader>rE",
        function()
          require("telescope").extensions.rest.select_env()
        end,
        desc = "Select env (Telescope)",
        ft = "http",
      },
    },
  },
}

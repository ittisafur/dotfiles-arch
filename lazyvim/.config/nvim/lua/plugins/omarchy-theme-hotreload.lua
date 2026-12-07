local M = {}

return {
	{
		name = "theme-hotreload",
		dir = vim.fn.stdpath("config"),
		lazy = false,
		priority = 1000,
		config = function()
			local transparency_file = vim.fn.stdpath("config") .. "/plugin/after/transparency.lua"

			vim.api.nvim_create_autocmd("User", {
				pattern = "LazyReload",
				callback = function()
					-- Unload the theme module
					package.loaded["plugins.theme"] = nil

					vim.schedule(function()
						local ok, theme_spec = pcall(require, "plugins.theme")
						if not ok then
							return
						end

						-- Find the theme plugin and unload it
						local theme_plugin_name = nil
						for _, spec in ipairs(theme_spec) do
							if spec[1] and spec[1] ~= "LazyVim/LazyVim" then
								theme_plugin_name = spec.name or spec[1]
								break
							end
						end

						-- Clear all highlight groups before applying new theme
						vim.cmd("highlight clear")
						if vim.fn.exists("syntax_on") then
							vim.cmd("syntax reset")
						end

						-- Match colors.toml so a light Omarchy theme is not forced dark.
						local colors_path = vim.fn.expand("~/.local/state/omarchy/current/theme/colors.toml")
						local colors_fd = io.open(colors_path, "rb")
						local theme_mode = "dark"
						if colors_fd then
							local colors = colors_fd:read("*a") or ""
							colors_fd:close()
							theme_mode = colors:match('\nmode%s*=%s*"(light)"')
								or colors:match('\nmode%s*=%s*"(dark)"')
								or colors:match('^mode%s*=%s*"(light)"')
								or colors:match('^mode%s*=%s*"(dark)"')
								or "dark"
						end
						vim.o.background = theme_mode

						-- Unload theme plugin modules to force full reload
						if theme_plugin_name then
							local plugin = require("lazy.core.config").plugins[theme_plugin_name]
							if plugin then
								-- Unload all lua modules from the plugin directory
								local plugin_dir = plugin.dir .. "/lua"
								require("lazy.core.util").walkmods(plugin_dir, function(modname)
									package.loaded[modname] = nil
									package.preload[modname] = nil
								end)
							end
						end

						-- Find and apply the new colorscheme
						for _, spec in ipairs(theme_spec) do
							if spec[1] == "LazyVim/LazyVim" and spec.opts and spec.opts.colorscheme then
								local colorscheme = spec.opts.colorscheme

								-- Load the colorscheme plugin
								require("lazy.core.loader").colorscheme(colorscheme)

								vim.defer_fn(function()
									-- Apply the colorscheme (it will set background itself)
									pcall(vim.cmd.colorscheme, colorscheme)

									-- Force redraw to update all UI elements
									vim.cmd("redraw!")

									-- Reload transparency settings
									if vim.fn.filereadable(transparency_file) == 1 then
										vim.defer_fn(function()
											vim.cmd.source(transparency_file)

											-- Trigger UI updates for various plugins
											vim.api.nvim_exec_autocmds("ColorScheme", { modeline = false })
											vim.api.nvim_exec_autocmds("VimEnter", { modeline = false })

											-- Final redraw
											vim.cmd("redraw!")
										end, 5)
									end
								end, 5)

								break
							end
						end
					end)
				end,
			})

			if M.watcher or M.parent_watcher then
				return
			end

			-- omarchy theme set deletes current/theme and moves a new directory
			-- onto that path, so a watch on the theme directory goes silent
			-- after the first switch. The parent directory stays put.
			local parent = vim.fn.expand("~/.local/state/omarchy/current")
			local theme_dir = parent .. "/theme"
			local files = { "neovim.lua", "colors.toml" }
			local hashes = {}

			local function hash_file(path)
				local fd = io.open(path, "rb")
				if not fd then
					return false
				end
				local data = fd:read("*a") or ""
				fd:close()
				return vim.fn.sha256(data)
			end

			local function content_changed()
				local changed = false
				for _, name in ipairs(files) do
					local hash = hash_file(theme_dir .. "/" .. name)
					if hash ~= hashes[name] then
						hashes[name] = hash
						changed = true
					end
				end
				return changed
			end

			for _, name in ipairs(files) do
				hashes[name] = hash_file(theme_dir .. "/" .. name)
			end

			local timer = vim.uv.new_timer()
			M.timer = timer
			local schedule

			local function arm_theme()
				if M.watcher then
					M.watcher:stop()
					pcall(function()
						M.watcher:close()
					end)
					M.watcher = nil
				end
				local stat = vim.uv.fs_stat(theme_dir)
				if not stat or stat.type ~= "directory" then
					return false
				end
				local watcher = vim.uv.new_fs_event()
				local ok = watcher:start(theme_dir, {}, function(err)
					if err then
						return
					end
					schedule()
				end)
				if ok ~= 0 and ok ~= true then
					pcall(function()
						watcher:close()
					end)
					return false
				end
				M.watcher = watcher
				return true
			end

			local function reload_if_changed()
				if content_changed() then
					vim.api.nvim_exec_autocmds("User", { pattern = "LazyReload", modeline = false })
				end
			end

			schedule = function()
				timer:start(
					150,
					0,
					vim.schedule_wrap(function()
						if not arm_theme() then
							timer:start(
								150,
								0,
								vim.schedule_wrap(function()
									arm_theme()
									reload_if_changed()
								end)
							)
							return
						end
						reload_if_changed()
					end)
				)
			end

			local parent_stat = vim.uv.fs_stat(parent)
			if not parent_stat or parent_stat.type ~= "directory" then
				return
			end

			local parent_watcher = vim.uv.new_fs_event()
			M.parent_watcher = parent_watcher
			parent_watcher:start(parent, {}, function(err, filename)
				if err then
					return
				end
				if filename == nil or filename == "theme" then
					schedule()
				end
			end)

			arm_theme()
		end,
	},
}

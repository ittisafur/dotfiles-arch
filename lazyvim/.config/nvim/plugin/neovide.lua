if not vim.g.neovide then
	return
end

local function theme_field(key)
	local path = vim.fn.expand("~/.local/state/omarchy/current/theme/colors.toml")
	local fd = io.open(path, "rb")
	if not fd then
		return nil
	end
	local content = fd:read("*a") or ""
	fd:close()
	for line in content:gmatch("[^\r\n]+") do
		local value = line:match("^%s*" .. key .. '%s*=%s*"(.-)"')
		if value then
			return value
		end
	end
end

local function theme_background()
	local hex = theme_field("background")
	if hex and hex:match("^#%x%x%x%x%x%x$") then
		return hex
	end
	return "#1a1b26"
end

-- Neovide fills the window from the Normal highlight. A cleared background
-- is black, which is not the Omarchy theme.
local function paint_theme()
	local hl = vim.api.nvim_get_hl(0, { name = "Normal", link = false })
	if hl.bg then
		return
	end
	local bg = theme_background()
	vim.api.nvim_set_hl(0, "Normal", { bg = bg })
	vim.api.nvim_set_hl(0, "NormalNC", { bg = bg })
end

local function apply()
	vim.g.neovide_opacity = 1.0
	vim.g.neovide_normal_opacity = 1.0
	vim.o.guifont = "JetBrainsMono Nerd Font:h12"
	paint_theme()

	vim.g.neovide_cursor_vfx_mode = "railgun"
	vim.g.neovide_cursor_vfx_particle_lifetime = 0.4
	vim.g.neovide_cursor_vfx_particle_density = 12
	vim.g.neovide_cursor_animation_length = 0.08
	vim.g.neovide_cursor_trail_size = 0.3
	vim.g.neovide_cursor_animate_in_insert_mode = true
	vim.g.neovide_cursor_animate_command_line = true
	vim.g.neovide_cursor_smooth_blink = true

	vim.g.neovide_scroll_animation_length = 0.15
	vim.g.neovide_position_animation_length = 0.12

	vim.g.neovide_hide_mouse_when_typing = true
	vim.g.neovide_padding_top = 10
	vim.g.neovide_padding_bottom = 10
	vim.g.neovide_padding_left = 10
	vim.g.neovide_padding_right = 10

	vim.g.neovide_floating_shadow = true
	vim.g.neovide_floating_blur_amount_x = 2
	vim.g.neovide_floating_blur_amount_y = 2
	vim.g.neovide_remember_window_size = true
end

apply()

vim.api.nvim_create_autocmd("ColorScheme", {
	callback = function()
		apply()
		-- transparency.lua is sourced after the colorscheme on a theme reload.
		vim.schedule(paint_theme)
	end,
})

vim.schedule(paint_theme)

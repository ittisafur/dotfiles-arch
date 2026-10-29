-- Personal overlay. Loaded last by ~/.config/hypr/hyprland.lua after Omarchy.
-- Edit these files, not the Omarchy copies in ~/.config/hypr/.
-- Re-add the dofile line in hyprland.lua after `omarchy refresh hyprland`.

local overlay_dir = os.getenv("HOME") .. "/dotfiles/hyprland/.config/hypr"

local function overlay(name)
  local path = overlay_dir .. "/" .. name
  local file = io.open(path, "r")
  if not file then
    return
  end
  file:close()
  dofile(path)
end

overlay("monitors.lua")
overlay("looknfeel.lua")
overlay("autostart.lua")
overlay("personal.lua")

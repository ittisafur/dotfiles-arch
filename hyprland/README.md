# hyprland package

Personal Quattro Lua overrides for Omarchy. Stow links these into `~/.config/hypr/`:

- `monitors.lua` — Xiaomi dual-monitor layout + workspace pins
- `input.lua` — us/bd Probhat keyboard + terminal scroll factors
- `looknfeel.lua` — animation tweaks
- `autostart.lua` — Mailspring
- `personal.lua` — window rules (wired via `require("hypr.personal")` in `hyprland.lua`)

Stock Omarchy `hyprland.lua` is left in place; the installer appends the personal require.

Legacy `.conf` overlays live under `archive/conf/` (not stowed).

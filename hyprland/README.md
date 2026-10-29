# hyprland package

Personal Quattro Lua overrides for Omarchy. Stow links these into `~/.config/hypr/`:

- `monitors.lua` — Xiaomi dual-monitor layout + workspace pins
- `input.lua` — us/bd Probhat keyboard + terminal scroll factors
- `looknfeel.lua` — animation tweaks
- `autostart.lua` — Mailspring
- `personal.lua` — window rules (wired via `require("hypr.personal")` in `hyprland.lua`)
- `bindings.lua` — Super shortcuts for Mailspring, Beekeeper, Postman, Slack, Discord, Trello, lazygit, WARP, weather

Stock Omarchy `hyprland.lua` is left in place; the installer appends the personal require.

| Shortcut | App |
|----------|-----|
| `SUPER + RETURN` | Foot (Omarchy default) |
| `SUPER + SHIFT + D` | Lazydocker (Omarchy default) |
| `SUPER + SHIFT + E` | Mailspring |
| `SUPER + SHIFT + K` | Beekeeper |
| `SUPER + SHIFT + L` | Lazygit |
| `SUPER + SHIFT + P` | Postman |
| `SUPER + SHIFT + T` | Trello |
| `SUPER + SHIFT + ALT + S` | Slack |
| `SUPER + SHIFT + ALT + D` | Discord |
| `SUPER + SHIFT + R` | WARP toggle |
| `SUPER + SHIFT + U` | Weather °C/°F |
| `SUPER + SHIFT + I` | Bangla / English toggle |
| `SUPER + SHIFT + H` | Hermes Desktop |
| `SUPER + SHIFT + ALT + H` | Hermes CLI (TUI) |
| `SUPER + K` | Full keybindings menu |

Also: `Ctrl+Space` cycles fcitx5; `im-toggle` / `bn` / `en` in the shell.

Legacy `.conf` overlays live under `archive/conf/` (not stowed).

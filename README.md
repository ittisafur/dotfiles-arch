# dotfiles-arch

Personal Arch/Omarchy dotfiles (stow packages) plus a POSIX bootstrap installer.
Shell: **bash** (Omarchy/DHH style) — zsh package kept in-repo but not installed.

## Quick start (fresh Omarchy)

```sh
git clone https://github.com/ittisafur/dotfiles-arch.git ~/dotfiles
cd ~/dotfiles
FORCE=1 ./install/main.sh
./install/test.sh
```

See [install/README.md](install/README.md).

## Packages

| Package | Notes |
|---------|-------|
| `hyprland` | Quattro Lua personal overrides |
| `omarchy` | Quickshell bar (`shell.json` + warp/cpu/ram) |
| `bash` | Personal aliases/functions/tokens layer |
| `lazyvim` | Neovim |
| `mise` | Tool versions (gcloud, node, …) |
| `tmux` | tmux.conf |
| `bin` | `token-*`, `weather-unit-toggle` |
| `zsh` | Legacy — not stowed |
| `waybar` | Archived — use `omarchy/` |

## Everyday helpers

```sh
token-set github
weather-unit-toggle        # °C <-> °F
weather-c / weather-f
```

Bengali phonetic: OpenBangla via fcitx5 (`ki koro` → কি করো). Not XKB Probhat.

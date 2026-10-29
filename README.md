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

## Secrets

Put secrets in **`~/.env`** or **`~/.tokens/`** only. Never commit them. See `.env.example`.

## Devtools (via `install/65-devtools.sh`)

Docker (service + optional sudoless group with `FORCE=1`), OpenJDK, Rust, Go, lazygit, lazydocker, default terminal **foot**.

## Claude-Mem / Postgres / Bangla

- **Claude-Mem**: `install/85-claude-mem.sh` — Cursor + Claude Code, worker at http://127.0.0.1:37700
- **Postgres**: `install/90-postgres.sh` — Docker `postgres18` + `psql`/`pgcli` (`DATABASE_URL` in `~/.env`)
- **Bangla/English**: `SUPER + SHIFT + I` or `im-toggle` / `bn` / `en` (OpenBangla phonetic; also `Ctrl+Space`)

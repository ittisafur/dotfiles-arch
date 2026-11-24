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
| `bin` | `token-*`, `weather-unit-toggle`, `wslp`, `im-toggle` |
| `zsh` | Legacy — not stowed |
| `waybar` | Archived — use `omarchy/` |

## Everyday helpers

```sh
token-set github
weather-unit-toggle        # °C <-> °F
weather-c / weather-f
wslp                         # Omarchy clipboard image/file → WSL tmux path
                             # Hyprland: SUPER+ALT+V
```

## Secrets

Put secrets in **`~/.env`** or **`~/.tokens/`** only. Never commit them. See `.env.example`.

## Devtools (via `install/65-devtools.sh`)

Docker (service + optional sudoless group with `FORCE=1`), OpenJDK, Rust, Go, lazygit, lazydocker, default terminal **foot**.

## Agents / plugins / Postgres / Bangla

Dedicated installer modules (pull repo → `FORCE=1 ./install/main.sh`):

| Script | What |
|--------|------|
| `install/85-hindsight.sh` | Hindsight agent memory (capture hook + MCP), http://127.0.0.1:8890 |
| `install/86-hermes.sh` | Hermes Desktop + CLI (GUI); CLI default agent = `cursor-agent` |
| `install/87-claude-plugins.sh` | Official plugins: commit-commands, feature-dev, code-review, LSPs, … |
| `install/90-postgres.sh` | Docker Postgres 18 + `psql`/`pgcli` |

- **Bangla/English**: `SUPER + SHIFT + I` / `im-toggle`
- **Hermes**: `SUPER + SHIFT + H` (desktop), `SUPER + SHIFT + ALT + H` (CLI)

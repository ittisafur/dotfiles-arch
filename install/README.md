# Omarchy bootstrap installer

```sh
git clone https://github.com/ittisafur/dotfiles-arch.git ~/dotfiles
cd ~/dotfiles
FORCE=1 ./install/main.sh
./install/test.sh
```

`FORCE=1` is non-interactive and adds you to the `docker` group (needs reboot once).

## Modules

| SKIP name | What it does |
|-----------|--------------|
| `deps` | Install `stow` |
| `dirs` | Create `~/Works`, `~/Projects`, `~/.env`, `~/.tokens`, … |
| `dotfiles` | Stow `bin bash lazyvim mise tmux omarchy hyprland` |
| `hypr` | Wire `hypr.personal`, reload Hyprland |
| `bar` | Quickshell bar scripts + `omarchy restart shell` |
| `tokens` | `~/.tokens` + bash `exports.sh` (gitignored) |
| `apps` | Beekeeper, WARP, Mailspring, Slack, Postman, aws/gcloud, webapps |
| `trackers` | AUR binaries: Upwork + upwork-wayland, TopTracker (Toptal) |
| `passwords` | Bitwarden + 1Password (GUI and CLI) |
| `devtools` | Docker, OpenJDK, Rust, Go, lazygit, lazydocker, **foot** default |
| `bash` | Personal bash layer in `~/.bashrc` |
| `bengali` | OpenBangla + fcitx5; `im-toggle` / `SUPER+SHIFT+I` |
| `claude-mem` | Claude-Mem for Cursor + Claude Code (local provider) |
| `hermes` | Full Hermes Agent: desktop+CLI, prefs, secrets sync, hub skills; default agent |
| `claude-plugins` | Official Claude plugins (commit/feature-dev/LSP/security/plugin-dev/…) |
| `claude-skills` | Anthropic skill packs (document / example / claude-api) |
| `agent-skills` | Cross-link Omarchy + Cursor skills into Claude/Hermes/Codex |
| `postgres` | Docker Postgres 18; creds from `~/.env` |
| `mysql` | Docker MySQL 8; creds from `~/.env` |

Agent modules live as dedicated files (same idea as Claude-Mem):

- [`85-claude-mem.sh`](85-claude-mem.sh) — memory worker
- [`86-hermes.sh`](86-hermes.sh) — Hermes full setup; prefs in [`../hermes/preferences.yaml`](../hermes/preferences.yaml)
- [`87-claude-plugins.sh`](87-claude-plugins.sh) — Claude Code plugins
- [`88-claude-skills.sh`](88-claude-skills.sh) — Anthropic document/example skills
- [`89-agent-skills.sh`](89-agent-skills.sh) — skill symlinks across agents

```sh
SKIP="apps bengali" ./install/main.sh
FORCE=1 SKIP="apps" ./install/main.sh
```

## Secrets (never in git)

1. Fill **`~/.env`** (`KEY=value`) — created by `dirs`, mode 600.
2. Or use **`token-set <name>`** → `~/.tokens/.<name>`.
3. Repo only has [`.env.example`](../.env.example). `.env` / `exports.sh` / `.tokens/` are gitignored.

## Weather °C / °F

```sh
weather-unit-toggle
```

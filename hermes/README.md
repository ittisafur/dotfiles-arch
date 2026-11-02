# Hermes Agent (dotfiles)

Managed by [`install/86-hermes.sh`](../install/86-hermes.sh).

| Path | Role |
|------|------|
| [`preferences.yaml`](preferences.yaml) | Non-secret defaults applied with `hermes config set` |
| `~/.config/omarchy/defaults/agent` | Omarchy CLI default → `cursor-agent` (Hermes is GUI; `HERMES_DEFAULT=1` overrides) |
| `~/.hermes/config.yaml` | Live Hermes config (runtime-owned) |
| `~/.hermes/.env` | Secrets (synced from `~/.env` when empty) |
| `~/.hermes/skills/` | Bundled + hub + linked Omarchy/Claude skills |

```sh
FORCE=1 SKIP="apps bengali postgres" ./install/main.sh   # includes hermes
hermes doctor
SUPER+SHIFT+H   # desktop
SUPER+SHIFT+ALT+H   # CLI in foot
```

Put `OPENROUTER_API_KEY` (and friends) in `~/.env` — see [`.env.example`](../.env.example).

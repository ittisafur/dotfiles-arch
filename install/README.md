# Omarchy bootstrap installer

```sh
git clone https://github.com/ittisafur/dotfiles-arch.git ~/dotfiles
cd ~/dotfiles
FORCE=1 ./install/main.sh
./install/test.sh
```

## Modules

| SKIP name | What it does |
|-----------|--------------|
| `deps` | Install `stow` |
| `dotfiles` | Stow `bin bash lazyvim mise tmux omarchy hyprland` |
| `hypr` | Wire `hypr.personal`, reload Hyprland |
| `bar` | Quickshell bar scripts + `omarchy restart shell` |
| `tokens` | `~/.tokens` + `~/.config/bash/exports.sh` |
| `apps` | Beekeeper, WARP, Mailspring, Slack, Postman, aws/gcloud, webapps |
| `bash` | Personal bash layer in `~/.bashrc` (not zsh) |
| `bengali` | OpenBangla + fcitx5 phonetic IM |

```sh
SKIP="apps bengali" ./install/main.sh
FORCE=1 SKIP="apps" ./install/main.sh
```

## Weather °C / °F

```sh
weather-unit-toggle          # toggle
weather-unit-toggle metric   # °C
weather-unit-toggle imperial # °F
```

Writes `~/.local/state/omarchy/settings/weather.json`.

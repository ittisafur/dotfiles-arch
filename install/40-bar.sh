# shellcheck shell=sh
# Ensure Omarchy Quickshell bar (Waybar successor) is applied.

install_bar() {
  _shell_json="$HOME/.config/omarchy/shell.json"
  _scripts="$HOME/.config/omarchy/bar/scripts"

  if [ ! -e "$_shell_json" ]; then
    die "missing $_shell_json — run install_dotfiles (omarchy package) first"
  fi

  if [ ! -d "$_scripts" ]; then
    die "missing $_scripts — omarchy bar scripts not linked"
  fi

  for _s in cpu-status.sh ram-status.sh warp-status.sh warp-toggle.sh sync-status.sh sync-now.sh; do
    if [ ! -e "$_scripts/$_s" ]; then
      die "missing bar script: $_scripts/$_s"
    fi
    chmod +x "$_scripts/$_s" 2>/dev/null || true
  done

  if command -v omarchy >/dev/null 2>&1; then
    log "restarting Omarchy shell"
    omarchy restart shell >/dev/null 2>&1 || warn "omarchy restart shell failed"
  else
    warn "omarchy CLI missing; skip shell restart"
  fi

  log "bar synced (shell.json + warp/cpu/ram scripts)"
}

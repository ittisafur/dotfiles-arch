# shellcheck shell=sh
# Tailscale mesh VPN — package, daemon, operator, Taildrop receive, bar plugin, admin webapp.
# Login is non-blocking: use TAILSCALE_AUTHKEY from ~/.env, or print a hint for `tailscale up`.

_pkg_present() {
  pacman -Q "$1" >/dev/null 2>&1
}

_tailscale_logged_in() {
  command -v tailscale >/dev/null 2>&1 || return 1
  # BackendState Running / NeedsLogin / Stopped — NeedsLogin means logged out.
  _state=$(tailscale status --json 2>/dev/null | sed -n 's/.*"BackendState"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)
  [ "$_state" = "Running" ] || [ "$_state" = "Starting" ]
}

_tailscale_operator_is_user() {
  command -v tailscale >/dev/null 2>&1 || return 1
  tailscale debug prefs 2>/dev/null | grep -Fq "\"OperatorUser\": \"$USER\""
}

_tailscale_webapp_present() {
  [ -f "$HOME/.local/share/applications/Tailscale.desktop" ] ||
    [ -f "$HOME/.local/share/applications/tailscale.desktop" ]
}

install_tailscale() {
  need_cmd omarchy

  if _pkg_present tailscale; then
    log "present: tailscale"
  else
    log "pkg: tailscale"
    omarchy pkg add tailscale || warn "failed: tailscale"
  fi

  if ! command -v tailscale >/dev/null 2>&1; then
    warn "tailscale binary missing; skip remaining steps"
    return 0
  fi

  if systemctl is-active --quiet tailscaled.service 2>/dev/null &&
    systemctl is-enabled --quiet tailscaled.service 2>/dev/null; then
    log "present: tailscaled.service"
  else
    log "enable --now tailscaled.service"
    sudo systemctl enable --now tailscaled.service || warn "failed: enable tailscaled"
  fi

  if _tailscale_operator_is_user; then
    log "present: tailscale operator=$USER"
  else
    log "tailscale set --operator=$USER"
    sudo tailscale set --operator="$USER" || warn "failed: set operator"
  fi

  if systemctl --user is-enabled --quiet omarchy-tailscale-receive.service 2>/dev/null &&
    systemctl --user is-active --quiet omarchy-tailscale-receive.service 2>/dev/null; then
    log "present: omarchy-tailscale-receive.service"
  else
    log "enable --now omarchy-tailscale-receive.service"
    systemctl --user enable --now omarchy-tailscale-receive.service ||
      warn "failed: omarchy-tailscale-receive.service"
  fi

  if command -v omarchy-plugin-enable >/dev/null 2>&1; then
    if omarchy-plugin-list 2>/dev/null | grep -E 'omarchy\.tailscale' | grep -qw enabled; then
      log "present: omarchy.tailscale plugin"
    else
      log "enable omarchy.tailscale plugin"
      omarchy-plugin-enable omarchy.tailscale || warn "failed: omarchy.tailscale plugin"
    fi
  fi

  if _tailscale_webapp_present; then
    log "present: Tailscale webapp"
  elif command -v omarchy-webapp-install >/dev/null 2>&1; then
    log "install Tailscale admin webapp"
    omarchy-webapp-install "Tailscale" "https://login.tailscale.com/admin/machines" \
      "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/tailscale-light.png" ||
      warn "failed: Tailscale webapp"
  fi

  # Non-blocking login — never call bare `tailscale up` (waits for browser).
  if _tailscale_logged_in; then
    log "present: tailscale logged in"
  elif [ -n "${TAILSCALE_AUTHKEY:-}" ]; then
    log "tailscale up --accept-routes (auth key)"
    tailscale up --accept-routes --auth-key="$TAILSCALE_AUTHKEY" ||
      warn "failed: tailscale up with auth key"
  else
    warn "tailscale logged out — run: tailscale up --accept-routes"
    warn "  (or set TAILSCALE_AUTHKEY in ~/.env and re-run this module)"
  fi
}

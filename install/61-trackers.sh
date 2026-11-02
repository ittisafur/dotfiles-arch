# shellcheck shell=sh
# Freelance trackers from AUR binaries only (no webapps).
# Upwork + upwork-wayland; TopTracker = Toptal's official time tracker.

_pkg_present() {
  pacman -Q "$1" >/dev/null 2>&1
}

_aur_add() {
  _pkg=$1
  if _pkg_present "$_pkg"; then
    log "present: $_pkg"
    return 0
  fi
  need_cmd omarchy
  log "AUR: $_pkg"
  # Prefer system python for AUR builds — mise python lacks distutils and
  # breaks gtk2 / g-ir-scanner (TopTracker dep chain).
  PATH="/usr/bin:/usr/local/bin:$PATH" omarchy pkg aur add "$_pkg" || warn "failed: $_pkg"
}

_repo_add() {
  _pkg=$1
  if _pkg_present "$_pkg"; then
    log "present: $_pkg"
    return 0
  fi
  need_cmd omarchy
  log "pkg: $_pkg"
  omarchy pkg add "$_pkg" || warn "failed: $_pkg"
}

install_trackers() {
  need_cmd omarchy

  # Tray indicators
  _repo_add libappindicator || _repo_add libappindicator-gtk3 || true

  # Prebuilt Electron for Upwork — avoids multi-hour electron36 Chromium compile
  log "AUR: electron36-bin (prebuilt provides electron36; skips Chromium source build)"
  _aur_add electron36-bin

  # Upwork first (needs electron36 provider), then Wayland helper
  _aur_add upwork
  _aur_add upwork-wayland

  # TopTracker = Qt RPM; AUR pulls gtk2 / libappindicator-gtk2 (build with system python)
  log "AUR: toptracker (Qt RPM; gtk2 AUR deps may take a few minutes)"
  _aur_add toptracker

  if ! command -v toptracker >/dev/null 2>&1 && [ ! -x /opt/toptracker/bin/TopTracker ]; then
    warn "toptracker binary missing after AUR install — check /opt/toptracker"
  fi
  if _pkg_present toptracker && ! _pkg_present libappindicator-gtk2; then
    warn "toptracker installed without libappindicator-gtk2 — tray may be incomplete"
  fi

  # Remove mistaken Toptal webapp launcher if present
  if [ -f "$HOME/.local/share/applications/Toptal.desktop" ] && \
    grep -q 'omarchy-launch-webapp' "$HOME/.local/share/applications/Toptal.desktop" 2>/dev/null; then
    rm -f "$HOME/.local/share/applications/Toptal.desktop"
    log "removed Toptal webapp launcher (use TopTracker AUR binary instead)"
  fi

  if [ -n "${DOTFILES_ROOT:-}" ] && [ -d "$DOTFILES_ROOT/hyprland" ]; then
    need_cmd stow
    stow -d "$DOTFILES_ROOT" -t "$HOME" -R hyprland 2>/dev/null || warn "stow hyprland failed"
  fi

  if [ -x "$HOME/.local/bin/upwork" ]; then
    log "upwork wrapper: $HOME/.local/bin/upwork"
  elif command -v upwork-wayland >/dev/null 2>&1; then
    warn "upwork wrapper missing — using upwork-wayland directly"
  else
    warn "upwork not on PATH yet (AUR install may still be running)"
  fi

  if [ -x "$HOME/.local/bin/toptracker" ]; then
    log "toptracker wrapper: $HOME/.local/bin/toptracker"
  fi

  update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
  omarchy refresh applications >/dev/null 2>&1 || true

  log "trackers module finished (AUR: electron36-bin, toptracker, upwork, upwork-wayland)"
}

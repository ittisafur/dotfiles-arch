# shellcheck shell=sh
# Password managers: Bitwarden + 1Password (GUI and CLI).

_pkg_present() {
  pacman -Q "$1" >/dev/null 2>&1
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

install_passwords() {
  need_cmd omarchy

  # Bitwarden (official repos)
  _repo_add bitwarden
  _repo_add bitwarden-cli

  # 1Password (Omarchy repo)
  _repo_add 1password
  _repo_add 1password-cli

  export PATH="$HOME/.local/bin:$PATH"

  if command -v bw >/dev/null 2>&1; then
    log "bw: $(bw --version 2>/dev/null | head -n1 || printf 'ok')"
  else
    warn "bitwarden-cli (bw) not on PATH"
  fi

  if command -v op >/dev/null 2>&1; then
    log "op: $(op --version 2>/dev/null | head -n1 || printf 'ok')"
  else
    warn "1password-cli (op) not on PATH"
  fi

  if command -v bitwarden >/dev/null 2>&1 || [ -f /usr/share/applications/bitwarden.desktop ]; then
    log "Bitwarden GUI present"
  else
    warn "Bitwarden GUI missing"
  fi

  if command -v 1password >/dev/null 2>&1 || [ -f /usr/share/applications/1password.desktop ]; then
    log "1Password GUI present"
  else
    warn "1Password GUI missing"
  fi

  log "passwords module finished (login interactively: bw login / op signin)"
}

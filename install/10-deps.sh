# shellcheck shell=sh
# Install base packages needed by the bootstrap.

install_deps() {
  log "checking bootstrap dependencies"

  if ! command -v stow >/dev/null 2>&1; then
    need_cmd omarchy
    log "installing stow"
    # Fresh installs ship without the sync DBs (only offline.db may exist): refresh when core/extra are absent.
    { [ -e /var/lib/pacman/sync/core.db ] && [ -e /var/lib/pacman/sync/extra.db ]; } || sudo pacman -Sy --noconfirm || warn "pacman -Sy failed"
    omarchy pkg add stow || die "failed to install stow"
  else
    log "stow present"
  fi

  need_cmd git
  need_cmd stow
  need_cmd bash
}

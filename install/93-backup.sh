# shellcheck shell=sh
# restic backups (bak), local-first: install tools, link units, init repos, enable timers.
#   BACKUP_ADOPT=1      fresh machine: restore `learnings` now (small, synchronous) and `works` in the
#                       BACKGROUND (detached, logged; progress in `bak status`) so main.sh never waits on a
#                       multi-GB download. Existing files are never overwritten; 
#   BACKUP_NO_SYSTEMD=1 skip enabling timers (containers, WSL without a user manager)
#   BACKUP_PUSH_IN_VM=1 enable bak-push.timer even inside a VM (by default a VM never pushes to the remote: `bak push` and
#                       sync-shutdown refuse there too, and VM snapshots carry the tag `vm` so a real restore never picks them)
#   BAK_PREBUILT=0      do not install the prebuilt Rust bak. By default the release pinned in install/bak-release.env goes to
#                       ${BAK_RS_PREFIX:-~/.local/libexec/bak}/bak (where the ~/.local/bin/bak shim runs it), sha256 + --version
#                       checked by install/bak-prebuilt.sh. No pin (empty values), offline or any failure: one log/warn line,
#                       the binary already there stays (or the shim keeps running bak-sh); never fails the module.
# Needs ~/.tokens/.restic_password. The remote (R2) is optional: without ~/.tokens/.restic_repository
# the backups are local-only and `bak push` no-ops. Nothing here blocks on the network (the pinned prebuilt
# download is time-capped and skipped when nothing is pinned).

_backup_configured() {
  _td=${BAK_TOKENS_DIR:-$HOME/.tokens}
  [ -r "$_td/.restic_password" ] || [ -n "${RESTIC_PASSWORD:-}${RESTIC_PASSWORD_FILE:-}" ]
}

# Prebuilt Rust bak (release pinned in install/bak-release.env, see install/bak-prebuilt.sh) into the shim's BAK_RS path.
_backup_install_rust_bak() {
  if [ "${BAK_PREBUILT:-}" = 0 ]; then
    log "bak (prebuilt): BAK_PREBUILT=0 — skipped"
    return 0
  fi
  if ! command -v install_bak_prebuilt_pinned >/dev/null 2>&1; then
    _bk_lib=${INSTALL_DIR:-$DOTFILES_ROOT/install}/bak-prebuilt.sh
    # shellcheck disable=SC1090
    [ -r "$_bk_lib" ] && . "$_bk_lib"
  fi
  if ! command -v install_bak_prebuilt_pinned >/dev/null 2>&1; then
    warn "bak (prebuilt): install/bak-prebuilt.sh not loaded — skipped"
    return 0
  fi
  install_bak_prebuilt_pinned bak "${BAK_RS_PREFIX:-$HOME/.local/libexec/bak}/bak" || true
  return 0
}

install_backup() {
  _repo_add restic
  _repo_add sqlite
  need_cmd restic
  need_cmd sqlite3

  # bin is already stowed by the dotfiles module; restic/systemd use --no-folding so
  # `systemctl enable` symlinks never land inside the repo checkout.
  # --no-folding: never turn ~/.local into a symlink to the repo (bak writes state under ~/.local/state)
  stow --no-folding -d "$DOTFILES_ROOT" -t "$HOME" -R bin || warn "stow bin failed"
  ensure_dir "$HOME/.config/backup"
  ensure_dir "$HOME/.config/systemd/user"
  for _pkg in restic systemd; do
    stow --no-folding -d "$DOTFILES_ROOT" -t "$HOME" -R "$_pkg" || die "stow failed for $_pkg"
  done
  [ -x "$HOME/.local/bin/bak" ] || die "bak not linked into ~/.local/bin"

  # The Rust bak, before anything runs bak (init/adopt) or a timer/unit is enabled. Never fatal.
  _backup_install_rust_bak || true

  if ! _backup_configured; then
    warn "backup not configured: token-set restic_password   (R2 later: restic_repository r2_access_key_id r2_secret_access_key)"
    warn "units are installed; re-run only this module afterwards (module: backup)"
    return 0
  fi

  # Local repo always; the remote one only when reachable. Never fatal.
  "$HOME/.local/bin/bak" init || warn "bak init reported a problem"

  if [ "${BACKUP_ADOPT:-}" = 1 ]; then
    log "adopting latest snapshots (existing files are kept)"
    "$HOME/.local/bin/bak" adopt learnings || warn "adopt learnings failed (re-run: bak adopt learnings)"
    "$HOME/.local/bin/bak" adopt works --background || warn "could not start the works restore"
    # browser profiles + keyring (moved in whole; an existing fresh profile/keyring is moved aside as *.pre-adopt.<ts>) and media
    BAK_ADOPT_REPLACE_BROWSERS=1 "$HOME/.local/bin/bak" adopt browsers --background || warn "could not start the browsers restore"
    "$HOME/.local/bin/bak" adopt media --background || warn "could not start the media restore"
    warn "browsers restore in the background: keep browsers closed until 'bak status' shows it done, then log out/in once (keyring)"
    warn "works is restoring in the background: bak status "
  fi

  if [ -n "${BACKUP_NO_SYSTEMD:-}" ]; then
    log "BACKUP_NO_SYSTEMD set: timers not enabled (run: bak run learnings / works ; bak push)"
    return 0
  fi
  if systemctl --user daemon-reload 2>/dev/null; then
    _timers="bak-learnings.timer bak-works.timer bak-tabs.timer bak-history.timer bak-browsers.timer bak-media.timer bak-databases.timer bak-downloads.timer bak-home.timer bak-push.timer bak-maintenance.timer"
    _in_vm=
    if [ -z "${BACKUP_PUSH_IN_VM:-}" ] && command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --quiet; then
      _in_vm=1
      _timers="bak-learnings.timer bak-works.timer bak-tabs.timer bak-history.timer bak-browsers.timer bak-media.timer bak-databases.timer bak-downloads.timer bak-home.timer bak-maintenance.timer"
      log "virtual machine detected: bak-push.timer not enabled so a test VM cannot write to the real remote (BACKUP_PUSH_IN_VM=1 to override)"
    fi
    # shellcheck disable=SC2086
    systemctl --user enable --now $_timers || warn "could not enable timers"
    # Bounded ExecStop safety net for direct systemctl poweroff / session stop (same VM skip as push).
    if [ -z "$_in_vm" ]; then
      systemctl --user enable --now bak-shutdown-push.service || warn "could not enable bak-shutdown-push.service"
    else
      log "virtual machine detected: bak-shutdown-push.service not enabled"
    fi
    log "timers: $(systemctl --user list-timers 'bak-*' --no-legend 2>/dev/null | wc -l) scheduled (bak status to check)"
  else
    warn "no systemd user manager here; schedule 'bak run learnings' hourly, 'bak run works' daily, 'bak push' every 15 min"
  fi
}

# Shared helpers for the Omarchy bootstrap installer (POSIX sh).
# shellcheck shell=sh

log() {
  printf '%s\n' "$*"
}

warn() {
  printf 'warn: %s\n' "$*" >&2
}

die() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

confirm() {
  printf '%s [y/N] ' "$1"
  if [ -n "${FORCE:-}" ]; then
    printf 'y (FORCE)\n'
    return 0
  fi
  if [ ! -t 0 ]; then
    printf 'n (non-interactive)\n'
    return 1
  fi
  read -r ans || return 1
  case "$ans" in
    y|Y|yes|YES) return 0 ;;
    *) return 1 ;;
  esac
}

backup_path() {
  _path=$1
  if [ -e "$_path" ] || [ -L "$_path" ]; then
    _bak="${_path}.bak.$(date +%s)"
    mv "$_path" "$_bak"
    log "backed up $_path -> $_bak"
  fi
}

ensure_dir() {
  mkdir -p "$1"
}

# The private overlay: machine-local, untracked additions (client repos, gcloud accounts, aliases, exclude
# patterns) that tracked code reads when present and skips when absent. Restored by secrets-import / bootstrap.sh
# from the secrets bundle; formats in private.example/ at the repo root.
private_dir() {
  printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/private"
}

# SKIP="a b": never run these modules. ONLY="a b": run nothing else (SKIP still wins).
should_skip() {
  _name=$1
  for _s in ${SKIP:-}; do
    [ "$_s" = "$_name" ] && return 0
  done
  if [ -n "${ONLY:-}" ]; then
    for _s in $ONLY; do
      [ "$_s" = "$_name" ] && return 1
    done
    return 0
  fi
  return 1
}

run_module() {
  # run_module name path
  _mod=$1
  _file=$2
  if should_skip "$_mod"; then
    log "skip: $_mod"
    return 0
  fi
  log "==> $_mod"
  # shellcheck disable=SC1090
  . "$_file"
}

# --- shared package helpers (previously copy-pasted into 7 modules) ---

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

_aur_add() {
  _pkg=$1
  if _pkg_present "$_pkg"; then
    log "present: $_pkg"
    return 0
  fi
  need_cmd omarchy
  log "AUR: $_pkg"
  # Source tarballs come from GitHub/other hosts and a single transient download failure is common
  # on first boot: retry twice before giving up.
  omarchy pkg aur add "$_pkg" && return 0
  warn "AUR install failed for $_pkg, retrying in 15s"
  # Drop the cached sources: a partial download often fails the second checksum check
  # against the same broken file in ~/.cache/yay (seen with postman-bin on the golden VM).
  rm -rf "${XDG_CACHE_HOME:-$HOME/.cache}/yay/$_pkg" \
    "${XDG_CACHE_HOME:-$HOME/.cache}/paru/$_pkg" 2>/dev/null || true
  sleep 15
  omarchy pkg aur add "$_pkg" && return 0
  warn "failed: $_pkg"
}

# --- sudo session -----------------------------------------------------------
# One password prompt for the whole bootstrap. With FORCE=1 (or SUDO_NOPASSWD=1) a
# *temporary* NOPASSWD drop-in is installed for this user and removed when the run
# ends (EXIT/INT/TERM) — plus a watchdog that removes it even if the run is SIGKILLed.
# Opt out with SUDO_NOPASSWD=0; then only a timestamp keepalive is used.
SUDO_KEEPALIVE_PID=
SUDO_WATCHDOG_PID=
SUDOERS_DROPIN=

_sudo_nopasswd_wanted() {
  [ "${SUDO_NOPASSWD:-}" = 0 ] && return 1
  [ "${SUDO_NOPASSWD:-}" = 1 ] && return 0
  [ -n "${FORCE:-}" ]
}

_sudo_nopasswd_begin() {
  _sf="/etc/sudoers.d/99-dotfiles-bootstrap"
  _st=$(mktemp)
  printf '# temporary: removed when install/main.sh exits\n%s ALL=(ALL) NOPASSWD: ALL\n' \
    "${USER:-$(id -un)}" >"$_st"
  if command -v visudo >/dev/null 2>&1 && ! sudo visudo -cf "$_st" >/dev/null 2>&1; then
    warn "sudoers drop-in failed validation; using timestamp keepalive instead"
    rm -f "$_st"
    return 1
  fi
  if ! sudo install -m 0440 -o root -g root "$_st" "$_sf"; then
    warn "could not install sudoers drop-in; using timestamp keepalive instead"
    rm -f "$_st"
    return 1
  fi
  rm -f "$_st"
  SUDOERS_DROPIN=$_sf
  # Watchdog: remove the drop-in as soon as this shell is gone, however it died.
  _wp=$$
  ( while kill -0 "$_wp" 2>/dev/null; do sleep 2; done; sudo -n rm -f "$_sf" ) >/dev/null 2>&1 &
  SUDO_WATCHDOG_PID=$!
  log "sudo: temporary passwordless sudo active for this run (removed on exit)"
}

_sudo_keepalive_begin() {
  [ -n "${SUDO_KEEPALIVE_PID:-}" ] && return 0
  _kp=$$
  # Redirect output: a lingering sleep would otherwise hold the log pipe open at exit.
  ( while kill -0 "$_kp" 2>/dev/null; do sleep 50; sudo -n -v 2>/dev/null || exit 0; done ) >/dev/null 2>&1 &
  SUDO_KEEPALIVE_PID=$!
}

sudo_session_begin() {
  command -v sudo >/dev/null 2>&1 || return 0
  if [ ! -t 0 ] && ! sudo -n true 2>/dev/null; then
    warn "no tty and no cached sudo; sudo-dependent steps may warn"
    return 0
  fi
  # `sudo -v` can demand a password even when `sudo -n true` already works (NOPASSWD rules
  # that are not the last match); only validate when passwordless sudo is not available.
  sudo -n true 2>/dev/null || sudo -v || { warn "sudo -v failed; continuing without sudo session"; return 0; }
  if _sudo_nopasswd_wanted && _sudo_nopasswd_begin; then
    return 0
  fi
  _sudo_keepalive_begin
}

sudo_session_end() {
  [ -n "${SUDO_KEEPALIVE_PID:-}" ] && kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
  SUDO_KEEPALIVE_PID=
  [ -n "${SUDO_WATCHDOG_PID:-}" ] && kill "$SUDO_WATCHDOG_PID" 2>/dev/null || true
  SUDO_WATCHDOG_PID=
  if [ -n "${SUDOERS_DROPIN:-}" ]; then
    sudo -n rm -f "$SUDOERS_DROPIN" 2>/dev/null || sudo rm -f "$SUDOERS_DROPIN" 2>/dev/null || \
      warn "REMOVE MANUALLY: sudo rm $SUDOERS_DROPIN"
    SUDOERS_DROPIN=
  fi
}

# Backwards-compatible names (used by install/vm/setup-host.sh).
sudo_keepalive() { sudo_session_begin; }
sudo_keepalive_stop() { sudo_session_end; }

# Omarchy posts first-login notices ("Setup Git", "Set your default agent") that stay up until dismissed, even after
# this installer has set the identity / default agent. Dismiss only the ones that are really resolved; best effort,
# needs the desktop session (the tier-2 unit passes its environment through).
dismiss_resolved_first_run_notices() {
  command -v omarchy-notification-dismiss >/dev/null 2>&1 || return 0
  if [ -n "$(cd / && git config user.name 2>/dev/null)" ] && [ -n "$(cd / && git config user.email 2>/dev/null)" ]; then
    omarchy-notification-dismiss "$(omarchy-i18n firstRun.gitTitle 2>/dev/null || echo 'Setup Git')" >/dev/null 2>&1 || true
  fi
  if command -v omarchy-default-agent >/dev/null 2>&1 && [ -n "$(omarchy-default-agent 2>/dev/null)" ]; then
    omarchy-notification-dismiss "Set your default agent" >/dev/null 2>&1 || true
  fi
  return 0
}

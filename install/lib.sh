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

should_skip() {
  _name=$1
  for _s in ${SKIP:-}; do
    [ "$_s" = "$_name" ] && return 0
  done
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

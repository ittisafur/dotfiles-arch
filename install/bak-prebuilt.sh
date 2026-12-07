# shellcheck shell=sh
# Prebuilt boot agent binaries (the Rust `bak` and `boot-agent`, boot repo apps/agent) from the boot repo's GitHub
# releases, pinned by version + sha256 in install/bak-release.env. Sourced by install/main.sh right after lib.sh
# (uses its log/warn) and used by the modules `backup` (93) and `boot-agent` (95); install/tests/bak-prebuilt.sh tests it.
# POSIX sh. Nothing here is fatal: every problem is a warning plus a non-zero status the caller ignores.
#
#   bak_release_load                       set BAK_RELEASE_VERSION, BAK_RELEASE_SHA256_BAK, BAK_RELEASE_SHA256_AGENT from the
#                                          pin file. The file is parsed (only `BAK_RELEASE_<KEY>=value` lines, surrounding
#                                          quotes stripped), never sourced or eval'd. A variable already set in the
#                                          environment wins, even when empty (the same rule as bak's bak.env).
#   install_bak_prebuilt <asset> <sha256> <dest> <name>
#                                          download <base>/agent-v<version>/<asset>, check its sha256 against <sha256> and
#                                          that `<file> --version` prints `<name> <version>`, then atomically replace <dest>.
#                                          Skipped when no version is pinned or <dest> already prints `<name> <version>`
#                                          or a newer `<name> X.Y.Z` (never downgrades a source build).
#   install_bak_prebuilt_pinned <bak|boot-agent> <dest>
#                                          the same with the asset name and sha256 taken from the pin (x86_64 only).
# Status of both installers: 0 = <dest> is the pinned version (installed now or already current); 1 = failed or not
# possible (offline, no curl, bad pin, checksum or --version mismatch): warned, temp file removed, <dest> untouched;
# 2 = nothing to do (no release pinned, other architecture): one log line. Callers: `... || true` or `if`.
#
# Env:
#   BAK_RELEASE_PIN_FILE   pin file (default $DOTFILES_ROOT/install/bak-release.env)
#   BAK_RELEASE_BASE_URL   TEST HOOK: replaces https://github.com/ittisafur/boot/releases/download (the download URL is
#                          <base>/agent-v<version>/<asset>). An https:// base keeps the TLS-only policy; a file:// base is
#                          accepted ONLY through this override (tests serve a local directory); anything else is refused.
#                          The default base is always fetched with --proto =https --proto-redir =https --tlsv1.2.

command -v log >/dev/null 2>&1 || log() { printf '%s\n' "$*"; }
command -v warn >/dev/null 2>&1 || warn() { printf 'warn: %s\n' "$*" >&2; }

BAK_RELEASE_DEFAULT_BASE_URL=https://github.com/ittisafur/boot/releases/download

bak_release_pin_file() {
  printf '%s\n' "${BAK_RELEASE_PIN_FILE:-${DOTFILES_ROOT:-$HOME/dotfiles}/install/bak-release.env}"
}

# bak_release_file_get <file> <key>: the value of the last `<key>=` line of <file> (surrounding "" or '' and a trailing
# CR stripped); prints nothing when the file or the key is absent. <key> must be BAK_RELEASE_[A-Z0-9_]+.
bak_release_file_get() {
  case $2 in BAK_RELEASE_*) ;; *) return 1 ;; esac
  case ${2#BAK_RELEASE_} in ''|*[!A-Z0-9_]*) return 1 ;; esac
  [ -r "$1" ] || return 0
  _brg_v=
  while IFS= read -r _brg_l || [ -n "$_brg_l" ]; do
    case $_brg_l in "$2="*) _brg_v=${_brg_l#*=} ;; esac
  done <"$1"
  _brg_cr=$(printf '\r')
  _brg_v=${_brg_v%"$_brg_cr"}
  case $_brg_v in
    \"*\") _brg_v=${_brg_v#\"}; _brg_v=${_brg_v%\"} ;;
    \'*\') _brg_v=${_brg_v#\'}; _brg_v=${_brg_v%\'} ;;
  esac
  printf '%s\n' "$_brg_v"
}

bak_release_load() {
  _brl_f=$(bak_release_pin_file)
  [ -n "${BAK_RELEASE_VERSION+x}" ] || BAK_RELEASE_VERSION=$(bak_release_file_get "$_brl_f" BAK_RELEASE_VERSION)
  [ -n "${BAK_RELEASE_SHA256_BAK+x}" ] || BAK_RELEASE_SHA256_BAK=$(bak_release_file_get "$_brl_f" BAK_RELEASE_SHA256_BAK)
  [ -n "${BAK_RELEASE_SHA256_AGENT+x}" ] || BAK_RELEASE_SHA256_AGENT=$(bak_release_file_get "$_brl_f" BAK_RELEASE_SHA256_AGENT)
  return 0
}

_bp_is_sha256() {
  [ "${#1}" -eq 64 ] || return 1
  case $1 in *[!0-9a-f]*) return 1 ;; esac
  return 0
}

_bp_is_version() { # semver X.Y.Z with an optional -prerelease
  case $1 in ''|*[!0-9A-Za-z.-]*) return 1 ;; esac
  printf '%s\n' "$1" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$'
}

_bp_version_of() { # first line of `<file> --version` (10 s cap when timeout(1) exists)
  if command -v timeout >/dev/null 2>&1; then
    timeout 10 "$1" --version 2>/dev/null | head -n 1
  else
    "$1" --version 2>/dev/null | head -n 1
  fi
}

install_bak_prebuilt() {
  if [ "$#" -ne 4 ]; then
    warn "install_bak_prebuilt: usage: <asset> <sha256> <dest> <name>"
    return 1
  fi
  _bp_asset=$1 _bp_sha=$2 _bp_dest=$3 _bp_name=$4
  bak_release_load
  _bp_ver=${BAK_RELEASE_VERSION:-}
  if [ -z "$_bp_ver" ]; then
    log "$_bp_name (prebuilt): no release pinned ($(bak_release_pin_file)) — skipped"
    return 2
  fi
  if ! _bp_is_version "$_bp_ver"; then
    warn "$_bp_name (prebuilt): pinned version '$_bp_ver' is not X.Y.Z — skipped"
    return 1
  fi
  if ! _bp_is_sha256 "$_bp_sha"; then
    warn "$_bp_name (prebuilt): pinned sha256 for $_bp_asset is missing or not 64 lowercase hex — skipped"
    return 1
  fi
  case $_bp_asset in ''|*[!0-9A-Za-z._-]*)
    warn "$_bp_name (prebuilt): bad asset name '$_bp_asset' — skipped"
    return 1 ;;
  esac
  case $_bp_dest in /*) ;; *)
    warn "$_bp_name (prebuilt): destination must be an absolute path ($_bp_dest) — skipped"
    return 1 ;;
  esac
  if [ -d "$_bp_dest" ]; then
    warn "$_bp_name (prebuilt): $_bp_dest is a directory — skipped"
    return 1
  fi
  _bp_want="$_bp_name $_bp_ver"
  if [ -f "$_bp_dest" ] && [ -x "$_bp_dest" ]; then
    _bp_cur=$(_bp_version_of "$_bp_dest")
    if [ "$_bp_cur" = "$_bp_want" ]; then
      log "present: $_bp_want ($_bp_dest)"
      return 0
    fi
    # never downgrade: a newer build already there (a source build on a dev machine) stays
    _bp_curv=${_bp_cur#"$_bp_name "}
    if [ "$_bp_curv" != "$_bp_cur" ] && _bp_is_version "$_bp_curv" &&
      [ "$(printf '%s\n%s\n' "$_bp_ver" "$_bp_curv" | sort -V | tail -n 1)" = "$_bp_curv" ]; then
      log "present: $_bp_cur, newer than the pinned $_bp_ver ($_bp_dest) — kept"
      return 0
    fi
  fi
  if ! command -v curl >/dev/null 2>&1; then
    warn "$_bp_name (prebuilt): curl not found — skipped ($_bp_dest untouched)"
    return 1
  fi
  if ! command -v sha256sum >/dev/null 2>&1; then
    warn "$_bp_name (prebuilt): sha256sum not found — skipped ($_bp_dest untouched)"
    return 1
  fi
  _bp_base=${BAK_RELEASE_BASE_URL:-$BAK_RELEASE_DEFAULT_BASE_URL}
  _bp_base=${_bp_base%/}
  case $_bp_base in
    https://*) _bp_proto='=https' ;;
    file://*) _bp_proto='=file' ;;   # only reachable through the BAK_RELEASE_BASE_URL test hook
    *)
      warn "$_bp_name (prebuilt): BAK_RELEASE_BASE_URL must start with https:// (or file:// for tests): $_bp_base — skipped"
      return 1 ;;
  esac
  _bp_url=$_bp_base/agent-v$_bp_ver/$_bp_asset
  _bp_dir=$(dirname -- "$_bp_dest")
  if ! (umask 077 && mkdir -p -- "$_bp_dir"); then
    warn "$_bp_name (prebuilt): cannot create $_bp_dir — skipped"
    return 1
  fi
  # The temp file sits next to <dest> so the final mv is an atomic rename on the same filesystem.
  if ! _bp_tmp=$(mktemp "$_bp_dir/.$_bp_name.prebuilt.XXXXXX"); then
    warn "$_bp_name (prebuilt): cannot create a temp file in $_bp_dir — skipped"
    return 1
  fi
  log "$_bp_name (prebuilt): downloading $_bp_ver ($_bp_url)"
  if ! curl -fsSL --proto "$_bp_proto" --proto-redir "$_bp_proto" --tlsv1.2 \
      --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 300 -o "$_bp_tmp" "$_bp_url"; then
    warn "$_bp_name (prebuilt): download failed (offline, or no release agent-v$_bp_ver?) — skipped ($_bp_dest untouched)"
    rm -f -- "$_bp_tmp"
    return 1
  fi
  _bp_got=$(sha256sum -- "$_bp_tmp" | cut -d ' ' -f 1)
  if [ "$_bp_got" != "$_bp_sha" ]; then
    warn "$_bp_name (prebuilt): sha256 mismatch for $_bp_asset (got $_bp_got, pinned $_bp_sha) — rejected ($_bp_dest untouched)"
    rm -f -- "$_bp_tmp"
    return 1
  fi
  if ! chmod 755 "$_bp_tmp"; then
    warn "$_bp_name (prebuilt): chmod failed on $_bp_tmp — skipped"
    rm -f -- "$_bp_tmp"
    return 1
  fi
  _bp_have=$(_bp_version_of "$_bp_tmp")
  if [ "$_bp_have" != "$_bp_want" ]; then
    warn "$_bp_name (prebuilt): downloaded binary reports '$_bp_have', expected '$_bp_want' — rejected ($_bp_dest untouched)"
    rm -f -- "$_bp_tmp"
    return 1
  fi
  if ! mv -f -- "$_bp_tmp" "$_bp_dest"; then
    warn "$_bp_name (prebuilt): could not move the download into $_bp_dest — skipped"
    rm -f -- "$_bp_tmp"
    return 1
  fi
  log "$_bp_name (prebuilt): installed $_bp_ver -> $_bp_dest"
  return 0
}

install_bak_prebuilt_pinned() { # <bak|boot-agent> <dest>
  bak_release_load
  case $1 in
    bak) _bpp_sha=${BAK_RELEASE_SHA256_BAK:-} ;;
    boot-agent) _bpp_sha=${BAK_RELEASE_SHA256_AGENT:-} ;;
    *) warn "install_bak_prebuilt_pinned: unknown binary '$1' (bak or boot-agent)"; return 1 ;;
  esac
  if [ -n "${BAK_RELEASE_VERSION:-}" ]; then
    _bpp_arch=$(uname -m 2>/dev/null || echo unknown)
    if [ "$_bpp_arch" != x86_64 ]; then
      log "$1 (prebuilt): releases ship x86_64 only, this is $_bpp_arch — skipped"
      return 2
    fi
  fi
  install_bak_prebuilt "$1-x86_64-linux-musl" "$_bpp_sha" "$2" "$1"
}

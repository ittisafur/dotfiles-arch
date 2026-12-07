# shellcheck shell=sh
# Install boot-agent (Rust, boot repo apps/agent) into ~/.local/bin, and the Rust `bak` next to the bak shim: built from
# source (the boot repo cloned by the `repos` module), or the prebuilt release pinned in install/bak-release.env.
# `bak push` calls `boot-agent browse-push` when it is on PATH. The age recipient/identity come from
# ~/.tokens (restored by the secrets bundle); nothing here reads or generates keys.
#   BOOT_REPO=<dir>          boot checkout (default ~/Works/LevantarLabs/boot)
#   BOOT_AGENT_PREFIX=<dir>  install dir (default ~/.local/bin)
#   BOOT_AGENT_NO_PKG=1      never try to install rust via pacman when cargo is missing
#   BOOT_INSTALL_BAK_RS=0    do not install the Rust `bak` (default 1: also install it, from the same build or prebuilt).
#                            ~/.local/bin/bak is a shim that runs it when present and falls back to the bash bak-sh.
#   BAK_RS_PREFIX=<dir>      install dir for the Rust bak (default ~/.local/libexec/bak; the shim's default BAK_RS)
#   BOOT_AGENT_PREBUILT=1    prefer the pinned prebuilt release over a source build (falls back to the build if it fails)
# Which way (prebuilt = install/bak-prebuilt.sh: download, sha256 against the pin, `--version` check, atomic rename):
#   BOOT_AGENT_PREBUILT=1          prebuilt boot-agent (+ prebuilt bak if none is installed); on failure / no pin: as below.
#   no boot repo                   prebuilt as above when a release is pinned, else skipped with a warning (as before).
#   repo, binaries up to date      nothing to do.
#   repo, no cargo on PATH         prebuilt as above when a release is pinned; else (no pin, or it failed) install rust via
#                                  pacman and build, as before.
#   repo + cargo                   build from source exactly as before (the pin is not used).
# Optional module: every problem is a warning, the module always exits 0.
# Rebuilds only when a wanted binary is missing or older than apps/agent/crates, Cargo.toml or Cargo.lock
# (apps/agent is a cargo workspace: crates/agent, crates/core, crates/bak). A prebuilt binary is replaced only when
# its `--version` differs from the pin, and a Rust bak already installed is never replaced from here (module backup
# keeps it on the pinned release).

install_boot_agent() {
  _ba_repo=${BOOT_REPO:-$HOME/Works/LevantarLabs/boot}
  _ba_prefix=${BOOT_AGENT_PREFIX:-$HOME/.local/bin}
  _ba_dir=$_ba_repo/apps/agent
  _ba_bin=$_ba_prefix/boot-agent
  _ba_bak=
  if [ "${BOOT_INSTALL_BAK_RS:-1}" = 1 ]; then _ba_bak=${BAK_RS_PREFIX:-$HOME/.local/libexec/bak}/bak; fi

  if [ "${BOOT_AGENT_PREBUILT:-}" = 1 ]; then
    if _ba_prebuilt "$_ba_bin" "$_ba_bak"; then return 0; fi
    log "boot-agent: no prebuilt installed (BOOT_AGENT_PREBUILT=1) — trying the source build"
  fi

  if [ ! -f "$_ba_dir/Cargo.toml" ]; then
    if [ "${BOOT_AGENT_PREBUILT:-}" != 1 ] && _ba_prebuilt "$_ba_bin" "$_ba_bak"; then return 0; fi
    warn "boot-agent: no boot repo at $_ba_repo (run module repos first; needs GitHub auth) — skipped"
    return 0
  fi

  # Up to date: every wanted binary is installed and newer than every source input.
  if _ba_fresh "$_ba_dir" "$_ba_bin" && { [ -z "$_ba_bak" ] || _ba_fresh "$_ba_dir" "$_ba_bak"; }; then
    log "present: boot-agent ($_ba_bin is up to date)${_ba_bak:+, bak ($_ba_bak is up to date)}"
    return 0
  fi

  # rustup/mise put cargo outside the default PATH of a fresh shell.
  PATH="$HOME/.cargo/bin:$PATH"
  if ! command -v cargo >/dev/null 2>&1 && command -v mise >/dev/null 2>&1; then
    _ba_mise=$(mise which cargo 2>/dev/null || true)
    [ -n "$_ba_mise" ] && PATH="$(dirname "$_ba_mise"):$PATH"
  fi
  # No cargo: a pinned prebuilt beats installing a whole toolchain. Without a pin (or if it fails): as before.
  if ! command -v cargo >/dev/null 2>&1 && [ "${BOOT_AGENT_PREBUILT:-}" != 1 ] && _ba_prebuilt "$_ba_bin" "$_ba_bak"; then
    return 0
  fi
  if ! command -v cargo >/dev/null 2>&1 && [ -z "${BOOT_AGENT_NO_PKG:-}" ] && command -v omarchy >/dev/null 2>&1; then
    log "boot-agent: cargo missing, installing rust"
    _repo_add rust || true
  fi
  if ! command -v cargo >/dev/null 2>&1; then
    warn "boot-agent: cargo not available (module devtools installs rust) — skipped"
    return 0
  fi

  log "boot-agent: building (cargo build --release --locked)"
  _ba_target=${CARGO_TARGET_DIR:-$_ba_dir/target}
  if ! ( cd "$_ba_dir" && CARGO_TARGET_DIR=$_ba_target cargo build --release --locked ); then
    warn "boot-agent: build failed — skipped (bak push still works without it)"
    return 0
  fi
  if [ ! -f "$_ba_target/release/boot-agent" ]; then
    warn "boot-agent: build produced no binary at $_ba_target/release/boot-agent — skipped"
    return 0
  fi
  ensure_dir "$_ba_prefix"
  if install -m 755 "$_ba_target/release/boot-agent" "$_ba_bin"; then
    log "boot-agent: installed $_ba_bin"
  else
    warn "boot-agent: could not install to $_ba_bin"
  fi
  if [ -n "$_ba_bak" ]; then
    if [ ! -f "$_ba_target/release/bak" ]; then
      warn "bak (Rust): build produced no binary at $_ba_target/release/bak — skipped (the shim keeps using bak-sh)"
    elif install -D -m 755 "$_ba_target/release/bak" "$_ba_bak"; then
      log "bak (Rust): installed $_ba_bak (the ~/.local/bin/bak shim now runs it; BAK_SH_FALLBACK=1 forces bak-sh)"
    else
      warn "bak (Rust): could not install to $_ba_bak"
    fi
  fi
  return 0
}

# _ba_prebuilt <boot-agent dest> <bak dest or empty>: pinned prebuilt boot-agent, plus the prebuilt bak when one is
# wanted and none is installed yet. 0 when boot-agent is now the pinned release; non-zero (logged/warned) otherwise.
_ba_prebuilt() {
  if ! command -v install_bak_prebuilt_pinned >/dev/null 2>&1; then
    _ba_lib=${INSTALL_DIR:-$DOTFILES_ROOT/install}/bak-prebuilt.sh
    # shellcheck disable=SC1090
    [ -r "$_ba_lib" ] && . "$_ba_lib"
  fi
  if ! command -v install_bak_prebuilt_pinned >/dev/null 2>&1; then
    warn "boot-agent: install/bak-prebuilt.sh not loaded — no prebuilt"
    return 1
  fi
  _ba_rc=0
  install_bak_prebuilt_pinned boot-agent "$1" || _ba_rc=$?
  [ "$_ba_rc" -eq 0 ] || return "$_ba_rc"
  if [ -n "$2" ]; then
    if [ -x "$2" ]; then
      log "present: bak (Rust) at $2 — left as is (module backup keeps it on the pinned release)"
    else
      install_bak_prebuilt_pinned bak "$2" || warn "bak (Rust): prebuilt not installed — the shim keeps using bak-sh"
    fi
  fi
  return 0
}

_ba_fresh() { # <agent dir> <binary>: the binary exists and no source input is newer
  [ -x "$2" ] && [ -z "$(find "$1/crates" "$1/Cargo.toml" "$1/Cargo.lock" -newer "$2" -print -quit 2>/dev/null)" ]
}

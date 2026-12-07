# shellcheck shell=sh
# Build + install boot-agent (Rust, from the boot repo cloned by the `repos` module) into ~/.local/bin.
# `bak push` calls `boot-agent browse-push` when it is on PATH. The age recipient/identity come from
# ~/.tokens (restored by the secrets bundle); nothing here reads or generates keys.
#   BOOT_REPO=<dir>          boot checkout (default ~/Works/LevantarLabs/boot)
#   BOOT_AGENT_PREFIX=<dir>  install dir (default ~/.local/bin)
#   BOOT_AGENT_NO_PKG=1      never try to install rust via pacman when cargo is missing
#   BOOT_INSTALL_BAK_RS=1    also install the Rust `bak` from the same workspace build (default off: not reviewed yet).
#                            ~/.local/bin/bak is a shim that runs it when present and falls back to the bash bak-sh.
#   BAK_RS_PREFIX=<dir>      install dir for the Rust bak (default ~/.local/libexec/bak; the shim's default BAK_RS)
# Optional module: every problem is a warning, the module always exits 0.
# Rebuilds only when a wanted binary is missing or older than apps/agent/crates, Cargo.toml or Cargo.lock
# (apps/agent is a cargo workspace: crates/agent, crates/core, crates/bak).

install_boot_agent() {
  _ba_repo=${BOOT_REPO:-$HOME/Works/LevantarLabs/boot}
  _ba_prefix=${BOOT_AGENT_PREFIX:-$HOME/.local/bin}
  _ba_dir=$_ba_repo/apps/agent
  _ba_bin=$_ba_prefix/boot-agent
  _ba_bak=
  if [ "${BOOT_INSTALL_BAK_RS:-}" = 1 ]; then _ba_bak=${BAK_RS_PREFIX:-$HOME/.local/libexec/bak}/bak; fi

  if [ ! -f "$_ba_dir/Cargo.toml" ]; then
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

_ba_fresh() { # <agent dir> <binary>: the binary exists and no source input is newer
  [ -x "$2" ] && [ -z "$(find "$1/crates" "$1/Cargo.toml" "$1/Cargo.lock" -newer "$2" -print -quit 2>/dev/null)" ]
}

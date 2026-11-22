# shellcheck shell=sh
# Build + install boot-agent (Rust, from the boot repo cloned by the `repos` module) into ~/.local/bin.
# `bak push` calls `boot-agent browse-push` when it is on PATH. The age recipient/identity come from
# ~/.tokens (restored by the secrets bundle); nothing here reads or generates keys.
#   BOOT_REPO=<dir>          boot checkout (default ~/Works/LevantarLabs/boot)
#   BOOT_AGENT_PREFIX=<dir>  install dir (default ~/.local/bin)
#   BOOT_AGENT_NO_PKG=1      never try to install rust via pacman when cargo is missing
# Optional module: every problem is a warning, the module always exits 0.
# Rebuilds only when the binary is missing or older than apps/agent/src, Cargo.toml or Cargo.lock.

install_boot_agent() {
  _ba_repo=${BOOT_REPO:-$HOME/Works/LevantarLabs/boot}
  _ba_prefix=${BOOT_AGENT_PREFIX:-$HOME/.local/bin}
  _ba_dir=$_ba_repo/apps/agent
  _ba_bin=$_ba_prefix/boot-agent

  if [ ! -f "$_ba_dir/Cargo.toml" ]; then
    warn "boot-agent: no boot repo at $_ba_repo (run module repos first; needs GitHub auth) — skipped"
    return 0
  fi

  # Up to date: installed and newer than every source input.
  if [ -x "$_ba_bin" ] \
    && [ -z "$(find "$_ba_dir/src" "$_ba_dir/Cargo.toml" "$_ba_dir/Cargo.lock" -newer "$_ba_bin" -print -quit 2>/dev/null)" ]; then
    log "present: boot-agent ($_ba_bin is up to date)"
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
  return 0
}

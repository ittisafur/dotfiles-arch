#!/bin/sh
# Regression: the pinned prebuilt installer (install/bak-prebuilt.sh) and its callers in modules backup (93) and
# boot-agent (95). Releases are served from a local directory through the BAK_RELEASE_BASE_URL test hook (file://);
# the "binaries" are shell scripts printing `<name> 9.9.9` for --version. Fake HOME under a temp dir: no network,
# nothing real installed, no ~/.local/libexec/bak touched.
# Usage: ./install/tests/bak-prebuilt.sh   (skips cleanly without curl or sha256sum)
set -eu
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}
fail=0
ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*" >&2; fail=1; }
command -v curl >/dev/null 2>&1 || { printf 'skip- curl not installed\n'; exit 0; }
command -v sha256sum >/dev/null 2>&1 || { printf 'skip- sha256sum not installed\n'; exit 0; }

T=$(mktemp -d "${TMPDIR:-/tmp}/bak-prebuilt.XXXXXX"); trap 'rm -rf "$T"' EXIT INT TERM
export HOME=$T/home DOTFILES_ROOT=$ROOT INSTALL_DIR=$ROOT/install
unset BAK_RELEASE_VERSION BAK_RELEASE_SHA256_BAK BAK_RELEASE_SHA256_AGENT BAK_RELEASE_BASE_URL BAK_PREBUILT \
  BOOT_AGENT_PREBUILT BOOT_INSTALL_BAK_RS BAK_RS_PREFIX BOOT_AGENT_PREFIX BOOT_REPO CARGO_TARGET_DIR 2>/dev/null || true
mkdir -p "$HOME"

# PATH farm: the system tools without cargo/rustc/mise/omarchy (95 must never build or install a toolchain here);
# a second farm also without curl.
FARM=$T/farm; NOCURL=$T/nocurl; mkdir -p "$FARM" "$NOCURL"
for d in /usr/bin /bin; do
  for f in "$d"/*; do
    n=${f##*/}; case $n in cargo|rustc|rustup|mise|omarchy) continue ;; esac
    [ -e "$FARM/$n" ] || ln -s "$f" "$FARM/$n" 2>/dev/null || true
    [ "$n" = curl ] || [ -e "$NOCURL/$n" ] || ln -s "$f" "$NOCURL/$n" 2>/dev/null || true
  done
done
export PATH=$FARM

# --- fake releases ---------------------------------------------------------------------------------------------
REL=$T/rel; BASE=file://$REL
mkfake() { # <file> <version line>
  mkdir -p "$(dirname "$1")"
  printf '#!/bin/sh\nif [ "${1:-}" = --version ]; then echo "%s"; exit 0; fi\necho "fake $*"\n' "$2" >"$1"
}
mkfake "$REL/agent-v9.9.9/bak-x86_64-linux-musl" "bak 9.9.9"
mkfake "$REL/agent-v9.9.9/boot-agent-x86_64-linux-musl" "boot-agent 9.9.9"
mkfake "$REL/agent-v9.9.9/liar" "bak 9.9.8"   # right checksum, wrong --version
sha() { sha256sum "$1" | cut -d ' ' -f 1; }
SHA_BAK=$(sha "$REL/agent-v9.9.9/bak-x86_64-linux-musl")
SHA_AGENT=$(sha "$REL/agent-v9.9.9/boot-agent-x86_64-linux-musl")
SHA_LIAR=$(sha "$REL/agent-v9.9.9/liar")
ZERO=0000000000000000000000000000000000000000000000000000000000000000

PIN_EMPTY=$T/empty.env; printf '# nothing pinned\nBAK_RELEASE_VERSION=\nBAK_RELEASE_SHA256_BAK=\nBAK_RELEASE_SHA256_AGENT=\n' >"$PIN_EMPTY"
PIN=$T/pin.env
printf 'BAK_RELEASE_VERSION="9.9.9"\nBAK_RELEASE_SHA256_BAK=%s\nBAK_RELEASE_SHA256_AGENT='"'"'%s'"'"'\n# BAK_RELEASE_VERSION=1.0.0 (comment, ignored)\nexport BAK_RELEASE_VERSION=6.6.6\nBAK_RELEASE_EVIL=$(touch %s/pwned)\n' \
  "$SHA_BAK" "$SHA_AGENT" "$T" >"$PIN"

# Runners (executables, so `env VAR=value <runner> ...` scopes test settings portably):
#   $FN <function> [args]     a helper of install/bak-prebuilt.sh under `set -eu`, like a module runs it
#   $MOD <module> <function>  a module function the way main.sh's run_tier does: `( set -e; install_x )`
# run [VAR=value ...] <runner> [args]: sets rc and writes stdout+stderr to $T/out.
FN=$T/fn MOD=$T/mod
printf '#!/bin/sh\nset -eu\n. "$DOTFILES_ROOT/install/lib.sh"; . "$DOTFILES_ROOT/install/bak-prebuilt.sh"\n"$@"\n' >"$FN"
printf '#!/bin/sh\nset -eu\n. "$DOTFILES_ROOT/install/lib.sh"; . "$DOTFILES_ROOT/install/bak-prebuilt.sh"; . "$DOTFILES_ROOT/install/$1"\n( set -e; "$2" )\n' >"$MOD"
chmod 755 "$FN" "$MOD"
run() { rc=0; env "$@" >"$T/out" 2>&1 || rc=$?; }
DEST=$T/libexec/bak/bak
clean_dir() { [ -z "$(find "$(dirname "$DEST")" -name '.*.prebuilt.*' 2>/dev/null)" ]; }

# (a) the pin file is parsed: quotes stripped, comments / `export` lines / unknown keys ignored, nothing executed
got=$(env BAK_RELEASE_PIN_FILE=$PIN sh -c '. "$1/install/bak-prebuilt.sh"; bak_release_load; printf "%s|%s|%s" "$BAK_RELEASE_VERSION" "$BAK_RELEASE_SHA256_BAK" "$BAK_RELEASE_SHA256_AGENT"' sh "$ROOT")
if [ "$got" = "9.9.9|$SHA_BAK|$SHA_AGENT" ] && [ ! -e "$T/pwned" ]; then ok "pin parsed (quotes stripped, export/comment/unknown lines ignored, never executed)"; else bad "pin parse: got '$got'"; fi
got=$(env BAK_RELEASE_PIN_FILE=$PIN BAK_RELEASE_VERSION=1.2.3 sh -c '. "$1/install/bak-prebuilt.sh"; bak_release_load; printf "%s|%s" "$BAK_RELEASE_VERSION" "$BAK_RELEASE_SHA256_BAK"' sh "$ROOT")
[ "$got" = "1.2.3|$SHA_BAK" ] && ok "environment wins over the pin file" || bad "env override: got '$got'"

# (b) empty pin: quiet skip (status 2), nothing created, no download attempted
export BAK_RELEASE_PIN_FILE=$PIN_EMPTY BAK_RELEASE_BASE_URL=$BASE
run "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
if [ "$rc" -eq 2 ] && grep -q 'no release pinned' "$T/out" && [ ! -e "$DEST" ] && [ ! -d "$(dirname "$DEST")" ]; then ok "empty pin: skipped (rc 2), nothing installed"; else bad "empty pin: rc=$rc $(cat "$T/out")"; fi
# an environment variable set to empty also wins over a pinned file
run BAK_RELEASE_PIN_FILE=$PIN BAK_RELEASE_VERSION= "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
[ "$rc" -eq 2 ] && [ ! -e "$DEST" ] && ok "BAK_RELEASE_VERSION= in the environment: skipped" || bad "empty env version: rc=$rc"

export BAK_RELEASE_PIN_FILE=$PIN
# (c) an existing binary + wrong / malformed sha256: rejected, existing dest untouched, temp file gone
mkfake "$DEST" "bak 0.0.1"; before=$(sha "$DEST")
run "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$ZERO" "$DEST" bak
if [ "$rc" -eq 1 ] && grep -q 'sha256 mismatch' "$T/out" && [ "$(sha "$DEST")" = "$before" ] && clean_dir; then ok "bad sha256: rejected, existing binary untouched, no temp file left"; else bad "bad sha: rc=$rc $(cat "$T/out")"; fi
run "$FN" install_bak_prebuilt bak-x86_64-linux-musl "ABC$ZERO" "$DEST" bak
[ "$rc" -eq 1 ] && grep -q 'not 64 lowercase hex' "$T/out" && [ "$(sha "$DEST")" = "$before" ] && ok "malformed sha256: refused before download" || bad "malformed sha: rc=$rc $(cat "$T/out")"
run BAK_RELEASE_VERSION='9.9.9;x' "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
[ "$rc" -eq 1 ] && grep -q 'not X.Y.Z' "$T/out" && ok "malformed version: refused" || bad "malformed version: rc=$rc"

# (d) right checksum but --version disagrees: rejected
run "$FN" install_bak_prebuilt liar "$SHA_LIAR" "$DEST" bak
if [ "$rc" -eq 1 ] && grep -q "reports 'bak 9.9.8', expected 'bak 9.9.9'" "$T/out" && [ "$(sha "$DEST")" = "$before" ] && clean_dir; then ok "--version mismatch after download: rejected, existing binary untouched"; else bad "version mismatch: rc=$rc $(cat "$T/out")"; fi

# (e) only https:// (and file:// via the hook) are accepted; offline / missing asset / no curl warn and skip
run BAK_RELEASE_BASE_URL=http://127.0.0.1:9 "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
[ "$rc" -eq 1 ] && grep -q 'must start with https://' "$T/out" && [ "$(sha "$DEST")" = "$before" ] && ok "plain http base refused" || bad "http base: rc=$rc $(cat "$T/out")"
run BAK_RELEASE_BASE_URL=file://$T/nowhere "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
[ "$rc" -eq 1 ] && grep -q 'download failed' "$T/out" && [ "$(sha "$DEST")" = "$before" ] && clean_dir && ok "missing release (offline): warned, untouched" || bad "missing release: rc=$rc $(cat "$T/out")"
run PATH=$NOCURL "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
[ "$rc" -eq 1 ] && grep -q 'curl not found' "$T/out" && [ "$(sha "$DEST")" = "$before" ] && ok "no curl: warned, untouched" || bad "no curl: rc=$rc $(cat "$T/out")"

# (f) good pin: installed (replacing the old binary), executable, prints the pinned version
run "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
if [ "$rc" -eq 0 ] && [ -x "$DEST" ] && [ "$("$DEST" --version)" = "bak 9.9.9" ] && clean_dir; then ok "good sha256: installed and executable"; else bad "install: rc=$rc $(cat "$T/out")"; fi
# fresh dest dir is created private
rm -rf "$T/libexec"; run "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
[ "$rc" -eq 0 ] && [ "$(stat -c %a "$(dirname "$DEST")")" = 700 ] && ok "missing dest dir created (mode 700)" || bad "dest dir: rc=$rc $(stat -c %a "$(dirname "$DEST")" 2>&1)"

# (g) second run: already current, no download (the release is gone and it still succeeds)
mv "$REL" "$REL.gone"
run "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
[ "$rc" -eq 0 ] && grep -q 'present: bak 9.9.9' "$T/out" && ! grep -q downloading "$T/out" && ok "second run: already current, skipped" || bad "second run: rc=$rc $(cat "$T/out")"
mv "$REL.gone" "$REL"
# (g2) a newer local build (source build on a dev machine) is never downgraded; an older one is replaced
keep=$(sha "$DEST")
mkfake "$DEST" "bak 9.10.0"; newer=$(sha "$DEST")
run "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
[ "$rc" -eq 0 ] && grep -q 'newer than the pinned 9.9.9' "$T/out" && [ "$(sha "$DEST")" = "$newer" ] && ! grep -q downloading "$T/out" \
  && ok "newer local build (9.10.0 > 9.9.9): kept, no download" || bad "no-downgrade: rc=$rc $(cat "$T/out")"
mkfake "$DEST" "bak 9.9.1"
run "$FN" install_bak_prebuilt bak-x86_64-linux-musl "$SHA_BAK" "$DEST" bak
[ "$rc" -eq 0 ] && [ "$(sha "$DEST")" = "$keep" ] && ok "older local build (9.9.1): replaced by the pin" || bad "upgrade: rc=$rc $(cat "$T/out")"

# (h) install_bak_prebuilt_pinned maps the name to <name>-x86_64-linux-musl and its pinned sha256
if [ "$(uname -m)" = x86_64 ]; then
  run "$FN" install_bak_prebuilt_pinned boot-agent "$T/bin/boot-agent"
  [ "$rc" -eq 0 ] && [ "$("$T/bin/boot-agent" --version)" = "boot-agent 9.9.9" ] && ok "pinned: boot-agent asset + SHA256_AGENT" || bad "pinned boot-agent: rc=$rc $(cat "$T/out")"
else
  printf 'skip- pinned asset mapping (not x86_64)\n'
fi

# --- module callers (they must never fail the module) -------------------------------------------------------------
# 93-backup: the prebuilt step alone (the rest needs restic/stow); BAK_PREBUILT=0 opts out
rm -rf "$T/libexec"
run BAK_PREBUILT=0 BAK_RS_PREFIX=$T/libexec/bak "$MOD" 93-backup.sh _backup_install_rust_bak
[ "$rc" -eq 0 ] && [ ! -e "$DEST" ] && grep -q 'BAK_PREBUILT=0' "$T/out" && ok "93: BAK_PREBUILT=0 skips" || bad "93 opt-out: rc=$rc $(cat "$T/out")"
run BAK_RELEASE_PIN_FILE=$PIN_EMPTY BAK_RS_PREFIX=$T/libexec/bak "$MOD" 93-backup.sh _backup_install_rust_bak
[ "$rc" -eq 0 ] && [ ! -e "$DEST" ] && ok "93: empty pin, module still succeeds" || bad "93 empty pin: rc=$rc $(cat "$T/out")"
run BAK_RELEASE_SHA256_BAK=$ZERO BAK_RS_PREFIX=$T/libexec/bak "$MOD" 93-backup.sh _backup_install_rust_bak
[ "$rc" -eq 0 ] && [ ! -e "$DEST" ] && grep -q 'sha256 mismatch' "$T/out" && ok "93: failed download never fails the module" || bad "93 failure: rc=$rc $(cat "$T/out")"
if [ "$(uname -m)" = x86_64 ]; then
  run BAK_RS_PREFIX=$T/libexec/bak "$MOD" 93-backup.sh _backup_install_rust_bak
  [ "$rc" -eq 0 ] && [ "$("$DEST" --version)" = "bak 9.9.9" ] && ok "93: installs the pinned bak into BAK_RS_PREFIX" || bad "93 install: rc=$rc $(cat "$T/out")"
  grep -q '_backup_install_rust_bak' "$ROOT/install/93-backup.sh" && \
    [ "$(grep -n '_backup_install_rust_bak || true' "$ROOT/install/93-backup.sh" | cut -d: -f1)" -lt "$(grep -n 'systemctl --user enable' "$ROOT/install/93-backup.sh" | head -n 1 | cut -d: -f1)" ] && \
    ok "93: prebuilt step runs before timers are enabled" || bad "93: prebuilt step not wired before the timers"

  # 95-boot-agent: no boot repo + a pin -> prebuilt boot-agent and bak (no cargo anywhere on PATH)
  rm -rf "$T/libexec" "$T/bin"
  export BOOT_REPO=$T/no-repo BOOT_AGENT_PREFIX=$T/bin BAK_RS_PREFIX=$T/libexec/bak BOOT_AGENT_NO_PKG=1
  run "$MOD" 95-boot-agent.sh install_boot_agent
  [ "$rc" -eq 0 ] && [ "$("$T/bin/boot-agent" --version)" = "boot-agent 9.9.9" ] && [ "$("$DEST" --version)" = "bak 9.9.9" ] \
    && ok "95: no repo + pin -> prebuilt boot-agent and bak (BOOT_INSTALL_BAK_RS defaults to 1)" || bad "95 no repo: rc=$rc $(cat "$T/out")"
  # an existing Rust bak is left alone; BOOT_INSTALL_BAK_RS=0 skips bak
  mkfake "$DEST" "bak 0.0.1"; rm -f "$T/bin/boot-agent"
  run "$MOD" 95-boot-agent.sh install_boot_agent
  [ "$rc" -eq 0 ] && [ "$("$DEST" --version)" = "bak 0.0.1" ] && [ -x "$T/bin/boot-agent" ] && ok "95: an installed Rust bak is not replaced" || bad "95 keep bak: rc=$rc $(cat "$T/out")"
  rm -rf "$T/libexec" "$T/bin"
  run BOOT_INSTALL_BAK_RS=0 "$MOD" 95-boot-agent.sh install_boot_agent
  [ "$rc" -eq 0 ] && [ -x "$T/bin/boot-agent" ] && [ ! -e "$DEST" ] && ok "95: BOOT_INSTALL_BAK_RS=0 -> boot-agent only" || bad "95 no bak: rc=$rc $(cat "$T/out")"
  # a repo but no cargo -> prebuilt (never a build, never a toolchain install)
  rm -rf "$T/libexec" "$T/bin"; mkdir -p "$T/repo/apps/agent/crates"; : >"$T/repo/apps/agent/Cargo.toml"
  run BOOT_REPO=$T/repo "$MOD" 95-boot-agent.sh install_boot_agent
  [ "$rc" -eq 0 ] && [ -x "$T/bin/boot-agent" ] && [ -x "$DEST" ] && ! grep -q 'building' "$T/out" && ok "95: repo without cargo + pin -> prebuilt" || bad "95 no cargo: rc=$rc $(cat "$T/out")"
  # empty pin + no cargo -> the old warning, rc 0, nothing installed
  rm -rf "$T/libexec" "$T/bin"
  run BOOT_REPO=$T/repo BAK_RELEASE_PIN_FILE=$PIN_EMPTY "$MOD" 95-boot-agent.sh install_boot_agent
  [ "$rc" -eq 0 ] && [ ! -e "$T/bin/boot-agent" ] && grep -q 'cargo not available' "$T/out" && ok "95: empty pin + no cargo -> skipped as before" || bad "95 empty pin: rc=$rc $(cat "$T/out")"
  # BOOT_AGENT_PREBUILT=1 with a bad pin falls through to the source path (here: no repo -> warning), rc 0
  run BOOT_AGENT_PREBUILT=1 BAK_RELEASE_SHA256_AGENT=$ZERO "$MOD" 95-boot-agent.sh install_boot_agent
  [ "$rc" -eq 0 ] && [ ! -e "$T/bin/boot-agent" ] && grep -q 'trying the source build' "$T/out" && grep -q 'no boot repo' "$T/out" \
    && ok "95: BOOT_AGENT_PREBUILT=1 + failing prebuilt -> source path, never fails" || bad "95 prebuilt fallback: rc=$rc $(cat "$T/out")"
else
  printf 'skip- module wiring cases (not x86_64)\n'
fi

[ "$fail" -eq 0 ] || exit 1

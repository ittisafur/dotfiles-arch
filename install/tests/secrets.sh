#!/bin/sh
# Regression for the secrets bundle round trip: secrets-export (--dry-run, --passphrase-file, stamp,
# --check) -> secrets-import / install/bootstrap.sh (shared allowlist, BOOT_PASSPHRASE_FILE).
# Everything runs against a throw-away HOME with dummy files; no network, nothing is uploaded.
# Usage: ./install/tests/secrets.sh   (skips cleanly without age)
set -eu
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}
EXP=$ROOT/bin/.local/bin/secrets-export
IMP=$ROOT/bin/.local/bin/secrets-import
BOOT=$ROOT/install/bootstrap.sh
fail=0
ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*"; fail=1; }
command -v age >/dev/null 2>&1 || { printf 'skip- age not installed\n'; exit 0; }
HAVE_PY=0; command -v python3 >/dev/null 2>&1 && HAVE_PY=1
HAVE_BP=0; command -v age-plugin-batchpass >/dev/null 2>&1 && HAVE_BP=1
if [ "$HAVE_PY" -eq 0 ] && [ "$HAVE_BP" -eq 0 ]; then printf 'skip- neither age-plugin-batchpass nor python3\n'; exit 0; fi
SH=$(command -v sh)
REAL_AGE=$(command -v age)

T=$(mktemp -d "${TMPDIR:-/tmp}/secrets-test.XXXXXX"); trap 'rm -rf "$T"' EXIT INT TERM
# The real state dir must never be touched: stamp paths come from XDG_STATE_HOME / HOME only.
export HOME=$T/home XDG_STATE_HOME=$T/state
unset BOOT_PASSPHRASE_FILE BOOT_OTP BOOTSTRAP_BUNDLE || true
mkdir -p "$HOME" "$XDG_STATE_HOME"
PASS='PPtest-zq7-Xv3-unique-9d2-notasecret'
printf '%s\n' "$PASS" >"$T/pw"; chmod 600 "$T/pw"
printf 'wrong-passphrase-for-test\n' >"$T/pw-bad"; chmod 600 "$T/pw-bad"
: >"$T/all.out"   # every command output below lands here; the passphrase must never be in it

# age shim: records argv + environment of every age invocation (to prove the value is in neither).
mkdir -p "$T/shim"
cat >"$T/shim/age" <<EOF
#!/bin/sh
{ printf 'ARGV:'; printf ' [%s]' "\$@"; printf '\n'; env; } >>"$T/age-seen"
exec "$REAL_AGE" "\$@"
EOF
chmod +x "$T/shim/age"
PATH_SHIM=$T/shim:$PATH

# Plain `age -d` driven through a pty (age reads the passphrase from /dev/tty), like a human typing it.
cat >"$T/feed.py" <<'EOF'
import os, pty, select, sys, time
pw = open(sys.argv[1], "rb").read().split(b"\n")[0].rstrip(b"\r")
want = int(sys.argv[2]); cmd = sys.argv[3:]
pid, fd = pty.fork()
if pid == 0:
    os.execvp(cmd[0], cmd)
sent = 0; buf = b""
while True:
    if not select.select([fd], [], [], 60)[0]:
        os.kill(pid, 9); break
    try: d = os.read(fd, 4096)
    except OSError: break
    if not d: break
    buf += d
    if sent < want and b"assphrase" in buf:
        time.sleep(0.05); os.write(fd, pw + b"\n"); sent += 1; buf = b""
st = os.waitpid(pid, 0)[1]
sys.exit(os.WEXITSTATUS(st) if os.WIFEXITED(st) else 128 + os.WTERMSIG(st))
EOF
plain_dec() { # $1 passfile $2 bundle $3 out  (interactive-style decrypt via pty, no plugin)
  python3 -I "$T/feed.py" "$1" 1 age -d -o "$3" "$2" >>"$T/all.out" 2>&1
}
# Build an age bundle from a tar with PASS (used for hand-made hostile bundles).
penc() { # $1 passfile $2 tar $3 out
  if [ "$HAVE_BP" -eq 1 ]; then AGE_PASSPHRASE_FD=3 age -e -j batchpass -o "$3" "$2" 3<"$1"
  else python3 -I "$T/feed.py" "$1" 2 age -p -o "$3" "$2" >>"$T/all.out" 2>&1; fi
}

# ---- dummy HOME ---------------------------------------------------------------
mkdir -p "$HOME/.ssh/agent" "$HOME/.tokens" "$HOME/.cloudflared/sub"
for f in .ssh/id_x .ssh/id_x.pub .ssh/authorized_keys .ssh/known_hosts .ssh/config .ssh/id_x.pem \
         .ssh/google_compute_engine .ssh/google_compute_engine.pub .tokens/.github .env .pgpass .my.cnf .cloudflared/x.json; do
  printf 'DUMMYSECRET-%s\n' "$f" >"$HOME/$f"
done
printf 'DUMMYSECRET-nested\n' >"$HOME/.cloudflared/sub/y.json"
printf 'DUMMYSECRET-agent\n' >"$HOME/.ssh/agent/sock"
printf 'DUMMYSECRET-unlisted\n' >"$HOME/.bashrc"
ln -s "$HOME/.env" "$HOME/.ssh/id_link"
# a name with spaces and digits (stamp parsing), and two paths that are hardlinks to one inode (tar would emit a link member)
ODD='.tokens/key 12 34'
printf 'DUMMYSECRET-odd\n' >"$HOME/$ODD"
printf 'DUMMYSECRET-hl\n' >"$HOME/.tokens/hl1"; ln "$HOME/.tokens/hl1" "$HOME/.tokens/hl2"
# the private overlay (any depth), deliberately too open on the exporting side: the importer must tighten it
PV=.config/dotfiles/private
mkdir -p "$HOME/$PV/bin"; chmod 755 "$HOME/$PV" "$HOME/$PV/bin"
printf 'DUMMYSECRET-overlay\n' >"$HOME/$PV/repos.tsv"; chmod 644 "$HOME/$PV/repos.tsv"
printf '#!/bin/sh\n# DUMMYSECRET-overlay-bin\n' >"$HOME/$PV/bin/x.sh"; chmod 755 "$HOME/$PV/bin/x.sh"
WANT=".cloudflared/x.json $PV/bin/x.sh $PV/repos.tsv .env .my.cnf .pgpass .ssh/authorized_keys .ssh/config .ssh/google_compute_engine .ssh/google_compute_engine.pub .ssh/id_x .ssh/id_x.pem .ssh/id_x.pub .ssh/known_hosts .tokens/.github"
WANT_ALL="$WANT .tokens/hl1 .tokens/hl2 $ODD"   # sorted as secrets-export lists them; $ODD has spaces, so never word-split this

run() { "$@" >"$T/last.out" 2>&1; _rc=$?; cat "$T/last.out" >>"$T/all.out"; return $_rc; }

# (a) dry-run: names only, never nested/links/unlisted, no stamp
run "$SH" "$EXP" --dry-run && _rc=0 || _rc=$?
got=$(sed -n 's/^  //p' "$T/last.out" | tr '\n' ' ' | sed 's/ $//')
if [ "$_rc" -eq 0 ] && [ "$got" = "$WANT_ALL" ]; then ok "dry-run lists exactly the bundled names (incl. authorized_keys)"; else bad "dry-run list differs (rc=$_rc): $got"; fi
if ! grep -q DUMMYSECRET "$T/last.out" && [ ! -e "$XDG_STATE_HOME/dotfiles/secrets-export.stamp" ]; then ok "dry-run prints no contents and writes no stamp"; else bad "dry-run leaked contents or wrote a stamp"; fi

# (b) --check with no stamp
run "$SH" "$EXP" --check && _rc=0 || _rc=$?
[ "$_rc" -eq 1 ] && ok "--check without a stamp exits 1" || bad "--check without a stamp exited $_rc"

# (c) export with --passphrase-file; the result must be a plain scrypt age file
if run env PATH="$PATH_SHIM" "$SH" "$EXP" --out "$T/b1.age" --passphrase-file "$T/pw"; then
  ok "export --out --passphrase-file succeeded"
else bad "export --out --passphrase-file failed: $(tail -n 3 "$T/last.out" | tr '\n' ' ')"; fi
if [ -s "$T/b1.age" ] && head -n 2 "$T/b1.age" | grep -q -- '-> scrypt '; then ok "bundle is a standard scrypt-stanza age file"; else bad "bundle header is not scrypt"; fi
if [ "$HAVE_PY" -eq 1 ]; then
  if plain_dec "$T/pw" "$T/b1.age" "$T/b1.tar" && tar -tf "$T/b1.tar" | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//' | grep -qxF "$WANT_ALL"; then
    ok "plain 'age -d' (pty-typed passphrase) decrypts the bundle; members == dry-run list"
  else bad "plain age -d did not decrypt the bundle to the expected members"; fi
  if plain_dec "$T/pw-bad" "$T/b1.age" "$T/b1.bad.tar"; then bad "wrong passphrase decrypted the bundle"; else ok "wrong passphrase is rejected"; fi
else
  printf 'skip- python3 missing: plain age -d pty checks\n'
fi

# (d) the batchpass-less fallback (python3 pty typing for age -p) gives an equally plain file
if [ "$HAVE_PY" -eq 1 ]; then
  mkdir -p "$T/nobp"
  for c in sh age python3 tar find sort stat sha256sum cut sed awk date mktemp rm mkdir mv chmod wc tr head grep shred cat env timeout dirname; do
    p=$(PATH=$PATH_SHIM command -v "$c" 2>/dev/null || true); [ -n "$p" ] && [ ! -e "$T/nobp/$c" ] && ln -s "$p" "$T/nobp/$c"
  done
  if PATH=$T/nobp command -v age-plugin-batchpass >/dev/null 2>&1; then
    printf 'skip- could not hide age-plugin-batchpass for the fallback test\n'
  else
    if run env PATH="$T/nobp" "$SH" "$EXP" --out "$T/b2.age" --passphrase-file "$T/pw" && plain_dec "$T/pw" "$T/b2.age" "$T/b2.tar" && [ -s "$T/b2.tar" ]; then
      ok "python3 pty fallback (no batchpass plugin) also yields a plain-age bundle"
    else bad "fallback export without the batchpass plugin failed"; fi
  fi
fi

# (e) stamp
ST=$XDG_STATE_HOME/dotfiles/secrets-export.stamp
if [ -f "$ST" ] && grep -q '^time=[0-9T:Z-]*$' "$ST" && grep -q '^bundle_sha256=[0-9a-f]\{64\}$' "$ST" \
   && grep -q '^bundle_size=[0-9]*$' "$ST" && grep -q '^manifest_sha256=[0-9a-f]\{64\}$' "$ST" \
   && grep -q '^[0-9][0-9]* [0-9][0-9]* \.env$' "$ST" && grep -q '^format=2$' "$ST" && ! grep -q DUMMYSECRET "$ST" && [ "$(stat -c %a "$ST")" = 600 ]; then
  ok "stamp written (time, bundle sha256/size, manifest hash; names/size/mtime only; mode 600)"
else bad "stamp missing or malformed"; fi
cp "$ST" "$T/stamp.before"
run "$SH" "$EXP" --dry-run || true
cmp -s "$ST" "$T/stamp.before" && ok "--dry-run leaves the stamp alone" || bad "--dry-run changed the stamp"

# (f) --check
run "$SH" "$EXP" --check && _rc=0 || _rc=$?
[ "$_rc" -eq 0 ] && ok "--check passes right after an export" || bad "--check failed right after an export (rc=$_rc)"
printf 'x\n' >"$HOME/.bashrc"; printf 'x\n' >"$HOME/.ssh/agent/other"; printf 'x\n' >"$HOME/.cloudflared/sub/z.json"
run "$SH" "$EXP" --check && _rc=0 || _rc=$?
[ "$_rc" -eq 0 ] && ok "--check ignores files that are not bundled" || bad "--check reacted to an unbundled file"
sleep 1; touch "$HOME/.env"; printf 'more\n' >>"$HOME/.tokens/.github"; printf 'more\n' >>"$HOME/$ODD"; rm -f "$HOME/.my.cnf"; printf 'new\n' >"$HOME/.tokens/extra"
run "$SH" "$EXP" --check && _rc=0 || _rc=$?
if [ "$_rc" -eq 1 ] && grep -q 'changed .env$' "$T/last.out" && grep -q 'changed .tokens/.github$' "$T/last.out" \
   && grep -q 'removed .my.cnf$' "$T/last.out" && grep -q 'added   .tokens/extra$' "$T/last.out" \
   && grep -qxF "  changed $ODD" "$T/last.out" && ! grep -q '\.ssh/id_x' "$T/last.out" && ! grep -q 'hl[12]' "$T/last.out" && ! grep -q 'DUMMYSECRET' "$T/last.out"; then
  ok "--check exits 1 and names exactly the changed/added/removed files"
else bad "--check after changes (rc=$_rc): $(tr '\n' '|' <"$T/last.out")"; fi

# (g) allowlist: identical function in bootstrap.sh and secrets-import, accepts all that export emits
for fn in bundle_path_ok decrypt_bundle age_dec; do
  sed -n "/^$fn()/,/^}/p" "$BOOT" >"$T/a.$fn"; sed -n "/^$fn()/,/^}/p" "$IMP" >"$T/b.$fn"
  if [ -s "$T/a.$fn" ] && cmp -s "$T/a.$fn" "$T/b.$fn"; then ok "$fn identical in bootstrap.sh and secrets-import"; else bad "$fn drifted between bootstrap.sh and secrets-import"; fi
done
for who in bootstrap import; do
  src=$BOOT; [ "$who" = import ] && src=$IMP
  sed -n '/^bundle_path_ok()/,/^}/p' "$src" >"$T/ok.sh"
  acc=1
  for n in $WANT .ssh .cloudflared .tokens .tokens/sub/deep .ssh/id_ed25519 .ssh/id_ed25519.pub .ssh/id_rsa $PV $PV/a/b/c; do
    sh -c '. "$1"; bundle_path_ok "$2"' _ "$T/ok.sh" "$n" || { acc=0; bad "$who allowlist rejects $n"; }
  done
  [ "$acc" -eq 1 ] && ok "$who allowlist accepts every path secrets-export can emit"
  rej=1
  for n in .ssh/foo/bar ../x /etc/passwd .bashrc .ssh/agent/sock .cloudflared/a/b .tokens/../x .ssh/../x .ssh/authorized_keys2 .ssh/random .config/x \
           .config/dotfiles .config/dotfiles/x .config/dotfiles/privatex $PV/../x $PV/a/../../x ""; do
    if sh -c '. "$1"; bundle_path_ok "$2"' _ "$T/ok.sh" "$n"; then rej=0; bad "$who allowlist accepts '$n'"; fi
  done
  [ "$rej" -eq 1 ] && ok "$who allowlist rejects nested, traversal, absolute and unlisted paths"
done

# (h) real import (secrets-import) and bootstrap import with BOOT_PASSPHRASE_FILE, no prompt
run_in() { # $1 home; rest: command (env HOME set)
  _h=$1; shift; mkdir -p "$_h"; HOME=$_h "$@" >"$T/last.out" 2>&1 </dev/null; _rc=$?; cat "$T/last.out" >>"$T/all.out"; return $_rc
}
chk_restored() { # $1 home $2 label
  _bad=0
  for n in $WANT; do [ -f "$1/$n" ] || { _bad=1; bad "$2: $n not restored"; }; done
  for n in .tokens/hl1 .tokens/hl2 "$ODD"; do [ -f "$1/$n" ] && [ ! -L "$1/$n" ] || { _bad=1; bad "$2: $n not restored"; }; done
  [ "$(stat -c %a "$1/.ssh/authorized_keys")" = 600 ] || { _bad=1; bad "$2: authorized_keys mode is not 600"; }
  [ "$(stat -c %a "$1/.ssh/id_x")" = 600 ] && [ "$(stat -c %a "$1/.ssh/id_x.pub")" = 644 ] \
    && [ "$(stat -c %a "$1/.cloudflared")" = 700 ] && [ "$(stat -c %a "$1/.cloudflared/x.json")" = 600 ] \
    && [ "$(stat -c %a "$1/.ssh")" = 700 ] || { _bad=1; bad "$2: key/dir modes wrong"; }
  [ "$(stat -c %a "$1/$PV")" = 700 ] && [ "$(stat -c %a "$1/$PV/bin")" = 700 ] && [ "$(stat -c %a "$1/$PV/repos.tsv")" = 600 ] \
    && [ "$(stat -c %a "$1/$PV/bin/x.sh")" = 700 ] || { _bad=1; bad "$2: private overlay modes wrong"; }
  [ "$_bad" -eq 0 ] && ok "$2: restored all files with 700/600 (.pub 644), authorized_keys 600, overlay 700/600 (+x kept)"
}
# a pre-existing, too open overlay dir (tar keeps existing dir modes): only the importer's chmod can tighten it
for _ih in imp1 boot1; do mkdir -p "$T/$_ih/$PV/bin"; chmod 755 "$T/$_ih/$PV" "$T/$_ih/$PV/bin"; done
if run_in "$T/imp1" env PATH="$PATH_SHIM" BOOT_PASSPHRASE_FILE="$T/pw" "$SH" "$IMP" --from "$T/b1.age"; then
  chk_restored "$T/imp1" "secrets-import"
else bad "secrets-import with BOOT_PASSPHRASE_FILE failed: $(tail -n 2 "$T/last.out" | tr '\n' ' ')"; fi
# existing authorized_keys is never overwritten
mkdir -p "$T/imp2/.ssh"; printf 'KEEPME\n' >"$T/imp2/.ssh/authorized_keys"; chmod 644 "$T/imp2/.ssh/authorized_keys"
if run_in "$T/imp2" env PATH="$PATH_SHIM" BOOT_PASSPHRASE_FILE="$T/pw" "$SH" "$IMP" --from "$T/b1.age" \
   && [ "$(cat "$T/imp2/.ssh/authorized_keys")" = KEEPME ] && [ "$(stat -c %a "$T/imp2/.ssh/authorized_keys")" = 600 ]; then
  ok "existing authorized_keys kept (content untouched, mode tightened to 600)"
else bad "existing authorized_keys was overwritten or not tightened"; fi
# wrong passphrase file: fails after 3 tries, restores nothing
if run_in "$T/imp3" env PATH="$PATH_SHIM" BOOT_PASSPHRASE_FILE="$T/pw-bad" "$SH" "$IMP" --from "$T/b1.age"; then bad "import with a wrong passphrase file succeeded"
elif [ ! -e "$T/imp3/.ssh" ] && grep -q '3/3\|Third miss' "$T/last.out"; then ok "wrong BOOT_PASSPHRASE_FILE: 3 tries then stop, nothing restored"
else bad "wrong passphrase import behaved oddly: $(tr '\n' '|' <"$T/last.out")"; fi
# unreadable BOOT_PASSPHRASE_FILE falls back to the tty prompt: detached from any terminal it must fail, not hang
if command -v setsid >/dev/null 2>&1 && command -v timeout >/dev/null 2>&1; then
  mkdir -p "$T/imp4"
  if BOOT_PASSPHRASE_FILE=$T/nope setsid -w timeout 20 "$SH" -c 'HOME=$1 "$2" "$3" --from "$4" </dev/null >"$5" 2>&1' _ "$T/imp4" "$SH" "$IMP" "$T/b1.age" "$T/last.out"; then
    bad "unreadable BOOT_PASSPHRASE_FILE did not fall back to prompting"
  else
    cat "$T/last.out" >>"$T/all.out"
    if grep -q 'not readable; prompting' "$T/last.out"; then ok "unreadable BOOT_PASSPHRASE_FILE warns and falls back to the prompt"; else bad "no fallback warning for an unreadable BOOT_PASSPHRASE_FILE"; fi
  fi
else printf 'skip- setsid/timeout missing: unreadable BOOT_PASSPHRASE_FILE fallback\n'; fi
# bootstrap.sh import-only run
if command -v curl >/dev/null 2>&1; then
  if run_in "$T/boot1" env PATH="$PATH_SHIM" BOOT_PASSPHRASE_FILE="$T/pw" BOOTSTRAP_BUNDLE="$T/b1.age" BOOTSTRAP_SKIP="pkgs gh clone run" "$SH" "$BOOT"; then
    chk_restored "$T/boot1" "bootstrap.sh"
  else bad "bootstrap.sh import failed: $(tail -n 3 "$T/last.out" | tr '\n' ' ')"; fi
else printf 'skip- curl missing: bootstrap.sh import run\n'; fi
# hostile bundles are refused by both, before anything is extracted
mkdir -p "$T/evil/.ssh/foo" "$T/evil2"; printf 'x\n' >"$T/evil/.ssh/foo/bar"; printf 'x\n' >"$T/evil/.bashrc"; printf 'x\n' >"$T/evil/.env"
tar -C "$T/evil" -cf "$T/evil1.tar" .env .ssh/foo/bar
tar -C "$T/evil" -cf "$T/evil2.tar" .env .bashrc
for e in 1 2; do
  penc "$T/pw" "$T/evil$e.tar" "$T/evil$e.age"
  if run_in "$T/ev$e-imp" env PATH="$PATH_SHIM" BOOT_PASSPHRASE_FILE="$T/pw" "$SH" "$IMP" --from "$T/evil$e.age"; then bad "secrets-import accepted hostile bundle $e"
  elif [ ! -e "$T/ev$e-imp/.env" ] && grep -q 'refusing unexpected path' "$T/last.out"; then ok "secrets-import refuses hostile bundle $e before extracting"
  else bad "hostile bundle $e handled oddly in secrets-import"; fi
  if command -v curl >/dev/null 2>&1; then
    if run_in "$T/ev$e-boot" env PATH="$PATH_SHIM" BOOT_PASSPHRASE_FILE="$T/pw" BOOTSTRAP_BUNDLE="$T/evil$e.age" BOOTSTRAP_SKIP="pkgs gh clone run" "$SH" "$BOOT"; then bad "bootstrap.sh accepted hostile bundle $e"
    elif [ ! -e "$T/ev$e-boot/.env" ] && grep -q 'refusing unexpected path' "$T/last.out"; then ok "bootstrap.sh refuses hostile bundle $e before extracting"
    else bad "hostile bundle $e handled oddly in bootstrap.sh"; fi
  fi
done

# (h2) hardlinked sources: the bundle holds regular files (no link members) and the importer accepts it
if [ "$HAVE_PY" -eq 1 ] && [ -s "$T/b1.tar" ] && ! tar -tvf "$T/b1.tar" | cut -c1 | grep -qE '[lh]' \
   && tar -tf "$T/b1.tar" | grep -qx '.tokens/hl1' && tar -tf "$T/b1.tar" | grep -qx '.tokens/hl2'; then
  ok "hardlinked sources are archived as regular files (no link members)"
elif [ "$HAVE_PY" -eq 0 ]; then printf 'skip- python3 missing: hardlink archive check\n'
else bad "hardlinked sources produced a link member (or the bundle lacks them)"; fi

# (h3) never extract through a symlink: a linked ~/.ssh or ~/.tokens, or a linked member path, is refused outright
sym_case() { # $1 label  $2 pre-existing link path (relative to home)  $3 link target dir/file
  _h=$T/sym-$1; mkdir -p "$_h/$(dirname "$2")" "$T/elsewhere-$1"
  case "$1" in file-*) printf 'untouched\n' >"$T/elsewhere-$1/f"; ln -s "$T/elsewhere-$1/f" "$_h/$2" ;;
    *) chmod 755 "$T/elsewhere-$1"; ln -s "$T/elsewhere-$1" "$_h/$2" ;; esac
  for who in import boot; do
    if [ "$who" = import ]; then
      run_in "$_h" env PATH="$PATH_SHIM" BOOT_PASSPHRASE_FILE="$T/pw" "$SH" "$IMP" --from "$T/b1.age" --force && _r=0 || _r=$?
    else
      command -v curl >/dev/null 2>&1 || continue
      run_in "$_h" env PATH="$PATH_SHIM" BOOT_PASSPHRASE_FILE="$T/pw" BOOTSTRAP_BUNDLE="$T/b1.age" BOOTSTRAP_SKIP="pkgs gh clone run" "$SH" "$BOOT" && _r=0 || _r=$?
    fi
    _extra=$(find "$T/elsewhere-$1" -mindepth 1 -type f ! -name f | wc -l)
    if [ "$_r" -ne 0 ] && grep -q 'is a symlink' "$T/last.out" && [ "$_extra" -eq 0 ] && [ ! -e "$_h/.ssh/id_x" ] && [ ! -e "$_h/.tokens/.github" ] \
       && { case "$1" in file-*) [ "$(cat "$T/elsewhere-$1/f")" = untouched ] ;; *) [ "$(stat -c %a "$T/elsewhere-$1")" = 755 ] ;; esac; }; then
      ok "$who refuses a symlinked ~/$2 (nothing extracted, link target untouched)"
    else bad "$who did not refuse a symlinked ~/$2 cleanly (rc=$_r): $(tr '\n' '|' <"$T/last.out" | cut -c1-200)"; fi
  done
}
sym_case ssh .ssh x
sym_case tokens .tokens x
sym_case cf .cloudflared x
sym_case file-env .env x
sym_case overlay "$PV" x
sym_case overlay-parent .config/dotfiles x

# (i) the passphrase value is in no output, no stamp, and never reached age's argv or environment
leak=0
grep -qF "$PASS" "$T/all.out" && { leak=1; bad "passphrase value appeared in command output"; }
grep -qF "$PASS" "$ST" && { leak=1; bad "passphrase value appeared in the stamp"; }
if [ -s "$T/age-seen" ]; then
  grep -qF "$PASS" "$T/age-seen" && { leak=1; bad "passphrase value reached age's argv or environment"; }
else leak=1; bad "age shim saw nothing (leak check is vacuous)"; fi
[ "$leak" -eq 0 ] && ok "passphrase value absent from all output, the stamp, and age's argv/environment"

[ "$fail" -eq 0 ] || exit 1

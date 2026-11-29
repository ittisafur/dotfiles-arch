#!/bin/sh
# Regression: the new-PC restore path of `bak` (VM guard, `vm` snapshot tag, foreground adopt retry + status,
# adopt-git-failed merge, secrets-bundle status line). Filesystem restic repos and a fake HOME under a temp dir only:
# no network (the only "remote" is a directory, clones go to a closed localhost port), no real state, no ~/.tokens.
# Usage: ./install/tests/restore.sh   (skips cleanly without restic)
set -eu
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}
BAK=$ROOT/bin/.local/bin/bak
SYNC=$ROOT/bin/.local/bin/sync-shutdown
fail=0
ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*" >&2; fail=1; }
command -v restic >/dev/null 2>&1 || { printf 'skip- restic not installed\n'; exit 0; }
command -v git >/dev/null 2>&1 || { printf 'skip- git not installed\n'; exit 0; }
REAL_RESTIC=$(command -v restic)

T=$(mktemp -d "${TMPDIR:-/tmp}/bak-restore.XXXXXX"); trap 'rm -rf "$T"' EXIT INT TERM
unset XDG_CONFIG_HOME   # fake HOMEs only: never the real private overlay (bak reads its bak-excludes.txt)

# --- stubs first in PATH; the rest of PATH is the system only (never the real ~/.local/bin) ---
STUB=$T/stub; mkdir -p "$STUB"
cat >"$STUB/systemd-detect-virt" <<'EOF'
#!/bin/sh
case ${FAKE_VIRT:-none} in none) exit 1 ;; *) [ "${1:-}" = --quiet ] || echo "$FAKE_VIRT"; exit 0 ;; esac
EOF
printf '#!/bin/sh\nexit 1\n' >"$STUB/docker"   # no Hindsight container: nothing real is ever dumped
cat >"$STUB/restic" <<EOF
#!/bin/sh
# fails the first \$RESTORE_FAILS \`restore\` calls, then behaves like the real restic
if [ "\${1:-}" = restore ] && [ -n "\${RESTORE_FAILS:-}" ]; then
  n=\$(cat "\$RESTORE_COUNT" 2>/dev/null || echo 0); n=\$((n + 1)); echo "\$n" >"\$RESTORE_COUNT"
  if [ "\$n" -le "\$RESTORE_FAILS" ]; then echo "stub restic: restore failed (\$n)" >&2; exit 1; fi
fi
exec $REAL_RESTIC "\$@"
EOF
cat >"$STUB/secrets-export" <<'EOF'
#!/bin/sh
# stub of the real tool: only knows --check (exit 0 fresh, 1 changed + names, other = trouble)
[ "${1:-}" = --check ] || exit 64
if [ -n "${STUB_SE_OUT:-}" ]; then printf '%s\n' "$STUB_SE_OUT"; elif [ "${STUB_SE_RC:-1}" = 1 ]; then printf 'alpha\nbeta\n'; fi
exit "${STUB_SE_RC:-1}"
EOF
# bak stand-in for sync-shutdown: records every call, reports nothing to do
cat >"$T/fake-bak" <<'EOF'
#!/bin/sh
echo "$*" >>"$FAKE_BAK_CALLS"
case $1 in changed) ;; pending-bytes) echo 0 ;; esac
exit 0
EOF
chmod +x "$STUB"/* "$T/fake-bak"
mkdir -p "$T/nosecrets"; for t in systemd-detect-virt docker restic; do ln -s "$STUB/$t" "$T/nosecrets/$t"; done
PATH_STUB=$STUB:/usr/bin:/bin
PATH_NOSE=$T/nosecrets:/usr/bin:/bin

# ---------- first-backup runs local tags in VMs and never invokes push ----------
FB=$T/first-backup; mkdir -p "$FB/.local/bin" "$FB/state"
cat >"$FB/.local/bin/bak" <<'EOF'
#!/bin/sh
echo "$*" >>"$FB_CALLS"
EOF
chmod +x "$FB/.local/bin/bak"
cat >"$T/first-backup-test.sh" <<EOF
#!/bin/sh
log() { echo "\$*" >>"\$FB_LOG"; }
warn() { echo "\$*" >>"\$FB_LOG"; }
die() { echo "\$*" >&2; exit 1; }
_backup_configured() { return 0; }
. "$ROOT/install/96-restore.sh"
_restore_wanted() { return 0; }
EOF
cat >>"$T/first-backup-test.sh" <<'EOF'
install_first_backup
EOF
: >"$T/fb-calls"; : >"$T/fb-log"
FB_CALLS=$T/fb-calls FB_LOG=$T/fb-log ROOT=$ROOT HOME=$FB BAK_STATE_DIR=$FB/state \
  BACKUP_ADOPT=1 FIRST_BACKUP_TAGS='learnings works' FIRST_BACKUP_TIMEOUT=9 FAKE_VIRT=kvm PATH="$PATH_STUB" \
  sh "$T/first-backup-test.sh" || bad "VM first-backup failed"
if [ "$(cat "$T/fb-calls")" = "run learnings
run works" ] && grep -q 'VM: local backups only' "$T/fb-log" && ! grep -q 'push' "$T/fb-calls"; then
  ok "first-backup runs local tags in a VM and never calls push"
else bad "VM first-backup calls/log wrong: $(tr '\n' ';' <"$T/fb-calls")"; fi
: >"$T/fb-calls"; : >"$T/fb-log"
FB_CALLS=$T/fb-calls FB_LOG=$T/fb-log ROOT=$ROOT HOME=$FB BAK_STATE_DIR=$FB/state \
  BACKUP_ADOPT=1 FIRST_BACKUP_IN_VM=0 FIRST_BACKUP_TAGS=learnings FAKE_VIRT=kvm PATH="$PATH_STUB" \
  sh "$T/first-backup-test.sh" || bad "FIRST_BACKUP_IN_VM=0 helper failed"
if [ ! -s "$T/fb-calls" ] && grep -q 'skipped (FIRST_BACKUP_IN_VM=0)' "$T/fb-log"; then
  ok "FIRST_BACKUP_IN_VM=0 skips VM local backups"
else bad "FIRST_BACKUP_IN_VM=0 did not skip"; fi

# --- environment: a "VM/old PC" home with work files, plus fresh "new PC" homes ---
OLD=$T/old; mkdir -p "$OLD/Works/proj" "$OLD/.local/state"
export RESTIC_PASSWORD=test-pw RESTIC_CACHE_DIR=$T/cache BAK_ENV_FILE=/dev/null BAK_TOKENS_DIR=$T/tokens \
  BAK_LOCAL_REPO=$T/local BAK_REPOSITORY=$T/remote BAK_EXCLUDES=$ROOT/restic/.config/backup/excludes.txt \
  BAK_WORKS_ROOTS=$OLD/Works BAK_OLD_HOME=$OLD BAK_HINDSIGHT_CONTAINER=bak-test-none BAK_MEM0_SSH=none BAK_BROWSE=0 \
  BAK_ADOPT_FG_DELAY=0 BAK_ADOPT_CLONE_TIMEOUT=20 BAK_HOST=testhost GIT_TERMINAL_PROMPT=0
unset RESTIC_REPOSITORY RESTIC_PASSWORD_FILE BAK_RESTORE_HOST BAK_ADOPT_ALLOW_VM BACKUP_PUSH_IN_VM BAK_SOURCE 2>/dev/null || true
mkdir -p "$BAK_TOKENS_DIR"
# bak as machine <home>: B_AS <home> args...  (state lives under that home, like the real thing)
B_AS() { h=$1; shift; env HOME="$h" BAK_STATE_DIR="$h/.local/state/bak" PATH="$PATH_STUB" "$BAK" "$@"; }
tags_of() { RESTIC_REPOSITORY=$1 restic snapshots --json 2>/dev/null | grep -o '"tags":\[[^]]*\]' || true; }
newhome() { mkdir -p "$T/$1/.local/state/bak"; printf '%s\n' "$T/$1"; }

RESTIC_REPOSITORY=$BAK_REPOSITORY restic init >/dev/null 2>&1
B_AS "$OLD" init >/dev/null 2>&1 || bad "bak init failed"

# ---------- (b) the vm tag at backup time ----------
echo real >"$OLD/Works/proj/a.txt"
FAKE_VIRT=none B_AS "$OLD" run works >"$T/run1.out" 2>&1 || bad "bak run works (not a vm) failed: $(tail -n2 "$T/run1.out")"
sleep 1; echo vm >"$OLD/Works/proj/a.txt"
FAKE_VIRT=kvm B_AS "$OLD" run works >"$T/run2.out" 2>&1 || bad "bak run works (vm) failed: $(tail -n2 "$T/run2.out")"
tg=$(tags_of "$BAK_LOCAL_REPO")
[ "$(printf '%s\n' "$tg" | grep -c '"works"\]')" = 1 ] && [ "$(printf '%s\n' "$tg" | grep -c '"vm"')" = 1 ] &&
  ok "only the snapshot made in the faked VM carries the tag vm" || bad "unexpected tags: $(printf '%s' "$tg" | tr '\n' ' ')"

# ---------- (a) a VM never pushes ----------
FAKE_VIRT=kvm B_AS "$OLD" push >"$T/push-vm.out" 2>&1 && bad "bak push succeeded inside a VM" || {
  grep -q REFUSED "$T/push-vm.out" && ok "bak push refuses inside a VM" || bad "bak push failed without the REFUSED message"; }
if [ ! -e "$OLD/.local/state/bak/last-push.ts" ] && [ "$(RESTIC_REPOSITORY=$BAK_REPOSITORY restic snapshots --json 2>/dev/null)" = "[]" ]; then
  ok "the refused push wrote nothing to the remote"; else bad "remote changed by a refused push"; fi
FAKE_VIRT=kvm BACKUP_PUSH_IN_VM=1 B_AS "$OLD" push >"$T/push-ovr.out" 2>&1 || bad "BACKUP_PUSH_IN_VM=1 push failed: $(tail -n3 "$T/push-ovr.out")"
if ! grep -q REFUSED "$T/push-ovr.out" && [ -e "$OLD/.local/state/bak/last-push.ts" ]; then ok "BACKUP_PUSH_IN_VM=1 lets bak push proceed"
else bad "override not honoured: $(tail -n3 "$T/push-ovr.out")"; fi
FAKE_VIRT=none B_AS "$OLD" push >"$T/push-pc.out" 2>&1 && ! grep -q REFUSED "$T/push-pc.out" && ok "bak push unaffected outside a VM" || bad "push guard fired outside a VM"

# sync-shutdown: same rule, checked before anything is closed
SS_ENV="SYNC_SHUTDOWN_SYNC_ONLY=1 SYNC_SHUTDOWN_DEADLINE=60 BAK_BIN=$T/fake-bak BAK_STATE_DIR=$T/ss-state FAKE_BAK_CALLS=$T/ss-calls HOME=$OLD"
: >"$T/ss-calls"
# shellcheck disable=SC2086
if env $SS_ENV FAKE_VIRT=kvm PATH="$PATH_STUB" "$SYNC" poweroff >"$T/ss-vm.out" 2>&1; then bad "sync-shutdown ran inside a VM"
elif grep -q REFUSED "$T/ss-vm.out" && [ ! -s "$T/ss-calls" ]; then ok "sync-shutdown refuses inside a VM (bak never called)"
else bad "sync-shutdown refusal wrong: $(tail -n2 "$T/ss-vm.out")"; fi
# shellcheck disable=SC2086
if env $SS_ENV FAKE_VIRT=kvm BACKUP_PUSH_IN_VM=1 PATH="$PATH_STUB" "$SYNC" poweroff >"$T/ss-ovr.out" 2>&1 && grep -q '^changed' "$T/ss-calls" &&
   ! grep -q REFUSED "$T/ss-ovr.out"; then ok "BACKUP_PUSH_IN_VM=1 lets sync-shutdown proceed"
else bad "sync-shutdown override not honoured: $(tail -n2 "$T/ss-ovr.out")"; fi

# ---------- (b) adopt skips vm snapshots ----------
N1=$(newhome new1)
B_AS "$N1" adopt works >"$T/ad1.out" 2>&1 || bad "adopt works failed: $(tail -n3 "$T/ad1.out")"
[ "$(cat "$N1/Works/proj/a.txt" 2>/dev/null)" = real ] && ok "adopt restores the non-vm snapshot although a vm one is newer" || bad "adopt picked: $(cat "$N1/Works/proj/a.txt" 2>/dev/null || echo nothing)"
N1B=$(newhome new1b)
BAK_ADOPT_ALLOW_VM=1 B_AS "$N1B" adopt works >"$T/ad1b.out" 2>&1 || bad "adopt with BAK_ADOPT_ALLOW_VM=1 failed"
[ "$(cat "$N1B/Works/proj/a.txt" 2>/dev/null)" = vm ] && ok "BAK_ADOPT_ALLOW_VM=1 allows the vm snapshot" || bad "ALLOW_VM did not pick the newest snapshot"
# a local repo holding only vm snapshots must fall through to the remote; give the remote the real snapshot
# (push copies only the latest one, which is the vm one here)
rid=$(RESTIC_REPOSITORY=$BAK_LOCAL_REPO restic snapshots --json 2>/dev/null | grep -o '"id":"[0-9a-f]\{64\}"' | head -n1 | cut -d'"' -f4)
RESTIC_REPOSITORY=$BAK_REPOSITORY RESTIC_FROM_REPOSITORY=$BAK_LOCAL_REPO RESTIC_FROM_PASSWORD=$RESTIC_PASSWORD restic copy "$rid" >/dev/null 2>&1 || bad "could not seed the remote"
ONLYVM=$T/onlyvm
RESTIC_REPOSITORY=$ONLYVM restic init >/dev/null 2>&1
FAKE_VIRT=kvm BAK_LOCAL_REPO=$ONLYVM B_AS "$OLD" run works >/dev/null 2>&1 || bad "vm-only local backup failed"
N1C=$(newhome new1c)
BAK_LOCAL_REPO=$ONLYVM B_AS "$N1C" adopt works >"$T/ad1c.out" 2>&1 || bad "adopt with a vm-only local repo failed: $(tail -n3 "$T/ad1c.out")"
if grep -q 'source: remote' "$T/ad1c.out" && [ "$(cat "$N1C/Works/proj/a.txt" 2>/dev/null)" = real ]; then ok "vm-only local repo: adopt falls through to the remote's real snapshot"
else bad "vm-only local repo not skipped ($(grep 'source:' "$T/ad1c.out" | head -n1))"; fi

# ---------- (c) foreground adopt: bounded retry + status file ----------
N2=$(newhome new2)
RESTORE_FAILS=2 RESTORE_COUNT=$T/count2 B_AS "$N2" adopt works >"$T/ad2.out" 2>&1 && rc=0 || rc=$?
if [ "$rc" = 0 ] && grep -q '^state=done' "$N2/.local/state/bak/adopt-works.status" && [ "$(cat "$T/count2")" = 3 ] &&
   [ "$(cat "$N2/Works/proj/a.txt" 2>/dev/null)" = real ]; then ok "restore failing twice: third attempt succeeds, status state=done"
else bad "retry flow wrong (rc=$rc, attempts=$(cat "$T/count2" 2>/dev/null), status=$(cat "$N2/.local/state/bak/adopt-works.status" 2>/dev/null | head -n1))"; fi
N3=$(newhome new3)
RESTORE_FAILS=999 RESTORE_COUNT=$T/count3 B_AS "$N3" adopt works >"$T/ad3.out" 2>&1 && rc=0 || rc=$?
if [ "$rc" != 0 ] && grep -q '^state=failed' "$N3/.local/state/bak/adopt-works.status" && [ "$(cat "$T/count3")" = 3 ]; then ok "permanently failing restore: 3 attempts, exit non-zero, status state=failed"
else bad "failure flow wrong (rc=$rc, attempts=$(cat "$T/count3" 2>/dev/null), status=$(head -n1 "$N3/.local/state/bak/adopt-works.status" 2>/dev/null))"; fi
B_AS "$N3" status >"$T/st3.out" 2>&1 || true
grep -q 'restore works: failed' "$T/st3.out" && ok "bak status shows the failed restore" || bad "bak status does not show the failed foreground restore"
B_AS "$N3" adopt works >"$T/ad3b.out" 2>&1 && grep -q '^state=done' "$N3/.local/state/bak/adopt-works.status" &&
  ok "re-running the failed restore ends in state=done" || bad "re-run after failure did not finish"

# ---------- (d) adopt-git-failed.tsv is merged, not overwritten ----------
N4=$(newhome new4); S4=$N4/.local/state/bak
URL=http://127.0.0.1:9/none.git      # closed port: the clone fails at once, nothing leaves the machine
row() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" origin "$URL" main ""; }
mkdir -p "$N4/Works/x" "$N4/Works/y" "$N4/Works/z"
{ row "$N4/Works/x"; row "$N4/Works/y"; } >"$S4/adopt-git-failed.tsv"   # tier-1 clone failures
row "$N4/Works/z" >"$S4/adopt-git-deferred.tsv"                          # what tier 2 will try
B_AS "$N4" adopt-git >"$T/ag1.out" 2>&1 || true
f=$S4/adopt-git-failed.tsv
if [ "$(wc -l <"$f")" = 3 ] && grep -q "Works/x	" "$f" && grep -q "Works/y	" "$f" && grep -q "Works/z	" "$f"; then ok "adopt-git keeps the tier-1 failures and adds its own"
else bad "failed list after adopt-git: $(cut -f1 "$f" | tr '\n' ' ')"; fi
mkdir -p "$N4/Works/y/.git"   # y got its .git meanwhile
B_AS "$N4" adopt-git >"$T/ag2.out" 2>&1 || true
if [ "$(wc -l <"$f")" = 2 ] && grep -q "Works/x	" "$f" && grep -q "Works/z	" "$f" && ! grep -q "Works/y	" "$f"; then ok "entries that have since succeeded are dropped; a path failing again is listed once"
else bad "failed list after the second adopt-git: $(cut -f1 "$f" | tr '\n' ' ')"; fi

# ---------- (e) secrets bundle line in bak status ----------
st_rc() { # stub-rc|none -> prints "<exit code>" and leaves the output in $T/se.out
  if [ "$1" = none ]; then env HOME="$N4" BAK_STATE_DIR="$S4" PATH="$PATH_NOSE" "$BAK" status >"$T/se.out" 2>&1 && echo 0 || echo $?
  else env HOME="$N4" BAK_STATE_DIR="$S4" PATH="$PATH_STUB" STUB_SE_RC="$1" "$BAK" status >"$T/se.out" 2>&1 && echo 0 || echo $?; fi
}
rc_none=$(st_rc none); grep -qi 'secrets bundle' "$T/se.out" && bad "secrets line printed without secrets-export"
rc1=$(st_rc 1)
if grep -q 'secrets bundle stale.*alpha beta' "$T/se.out"; then ok "bak status prints 'secrets bundle stale' with the changed names (stub --check rc 1)"; else bad "no stale line: $(grep -i secrets "$T/se.out")"; fi
rc0=$(st_rc 0); grep -q 'secrets bundle: up to date' "$T/se.out" && ok "bak status says up to date for --check rc 0" || bad "no fresh line for rc 0"
rcns=$(env HOME="$N4" BAK_STATE_DIR="$S4" PATH="$PATH_STUB" STUB_SE_RC=1 STUB_SE_OUT="no stamp (/x/secrets-export.stamp): run secrets-export once" "$BAK" status >"$T/se.out" 2>&1 && echo 0 || echo $?)
if grep -qi 'secrets bundle' "$T/se.out"; then bad "no stamp (freshly restored PC) still prints a secrets bundle line"; else ok "bak status says nothing about the bundle when no stamp exists (freshly restored PC)"; fi
rc9=$(st_rc 9); grep -qi 'secrets bundle' "$T/se.out" && bad "unknown --check result (rc 9) printed a line"
if [ "$rc_none" = "$rc1" ] && [ "$rc1" = "$rc0" ] && [ "$rc0" = "$rc9" ]; then ok "the secrets line never changes bak status's exit code (all $rc1)"
else bad "exit codes differ: none=$rc_none stale=$rc1 fresh=$rc0 unknown=$rc9"; fi

# VM status suppresses push freshness as a concern, while required missing snapshots still fail.
if env HOME="$N4" BAK_STATE_DIR="$S4" PATH="$PATH_STUB" FAKE_VIRT=kvm "$BAK" status >"$T/status-vm.out" 2>&1; then vm_rc=0; else vm_rc=$?; fi
if grep -q 'push: disabled in VMs (BACKUP_PUSH_IN_VM=1 to enable)' "$T/status-vm.out" &&
   ! grep -q 'last successful push: never' "$T/status-vm.out" && [ "$vm_rc" = 1 ]; then
  ok "VM bak status ignores missing push but still fails for missing required snapshots"
else bad "VM bak status output/rc wrong (rc=$vm_rc)"; fi
if env HOME="$N4" BAK_STATE_DIR="$S4" PATH="$PATH_STUB" FAKE_VIRT=none "$BAK" status >"$T/status-pc.out" 2>&1; then pc_rc=0; else pc_rc=$?; fi
if grep -q 'last successful push: never' "$T/status-pc.out" && ! grep -q 'push: disabled in VMs' "$T/status-pc.out" && [ "$pc_rc" = 1 ]; then
  ok "outside-VM bak status keeps last-push output and exit behaviour"
else bad "outside-VM status behavior changed (rc=$pc_rc)"; fi

[ "$fail" -eq 0 ] || exit 1

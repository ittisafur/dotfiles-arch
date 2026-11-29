#!/bin/sh
# Regression for the Tier-3 VM rig (install/vm/): syntax of every script, the A2Z dry run (no ssh/virsh call), the pty
# feeder's secret scrubbing/limits, the guest-status stuck logic, and clone-parity's table logic on two fake homes.
# Logic checks only: no VM, no network, no docker. Usage: ./install/tests/vmrig.sh
set -u
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}
V=$ROOT/install/vm
fail=0
ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*" >&2; fail=1; }
skip() { printf 'skip- %s\n' "$*"; }
T=$(mktemp -d "${TMPDIR:-/tmp}/vmrig.XXXXXX"); trap 'rm -rf "$T"' EXIT INT TERM
unset XDG_CONFIG_HOME   # fake HOMEs only: never the real private overlay (clone-parity reads its bak-excludes.txt)
TAB=$(printf '\t')

# ---- 1. syntax of every script in install/vm ---------------------------------------------------------------------
for f in "$V"/*.sh "$V"/shim/*; do
  [ -f "$f" ] || continue
  case $(head -n 1 "$f") in
    *bash*) sh=bash ;;
    *python*) continue ;;
    *) sh=sh ;;
  esac
  command -v "$sh" >/dev/null 2>&1 || { skip "$sh not installed: $(basename "$f")"; continue; }
  if "$sh" -n "$f" 2>"$T/syn.err"; then ok "$sh -n $(basename "$f")"; else bad "$sh -n $(basename "$f"): $(head -n 1 "$T/syn.err")"; fi
done
if command -v python3 >/dev/null 2>&1; then
  if python3 -I -c 'import ast,sys; ast.parse(open(sys.argv[1]).read())' "$V/pty-feed.py" 2>"$T/syn.err"; then ok "python parse pty-feed.py"; else bad "pty-feed.py does not parse"; fi
else skip "python3 missing"; fi
for f in test-a2z.sh clone-parity.sh guest-status.sh; do [ -x "$V/$f" ] && ok "$f is executable" || bad "$f not executable"; done

# ---- 2. A2Z dry run + guards: never reaches ssh/virsh -----------------------------------------------------------------
mkdir -p "$T/stub" "$T/h0"
for c in ssh virsh scp; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/calls"\nexit 99\n' "$c" "$T" >"$T/stub/$c"; chmod +x "$T/stub/$c"
done
: >"$T/calls"
if PATH="$T/stub:$PATH" HOME="$T/h0" A2Z_DRY_RUN=1 sh "$V/test-a2z.sh" "$T/a2z-out" >"$T/dry.out" 2>&1; then ok "A2Z_DRY_RUN exits 0"; else bad "A2Z_DRY_RUN failed: $(head -n 3 "$T/dry.out")"; fi
grep -q 'DRY RUN' "$T/dry.out" && grep -q 'snapshot-revert' "$T/dry.out" && grep -q 'boot.ittisafur.com' "$T/dry.out" && grep -q 'PASS only if' "$T/dry.out" \
  && ok "dry run prints the plan (revert, one-liner, verdict rule)" || bad "dry-run plan incomplete"
[ ! -s "$T/calls" ] && ok "dry run invoked neither ssh nor virsh" || bad "dry run called: $(head -n 2 "$T/calls")"
[ ! -e "$T/a2z-out" ] && ok "dry run created no outdir" || bad "dry run wrote $T/a2z-out"
# guard: a host env that would let the VM push is refused before any VM contact
: >"$T/calls"
PATH="$T/stub:$PATH" HOME="$T/h0" BACKUP_PUSH_IN_VM=1 sh "$V/test-a2z.sh" "$T/a2z-out" >"$T/guard.out" 2>&1; rc=$?
{ [ "$rc" -ne 0 ] && grep -q 'push' "$T/guard.out" && [ ! -s "$T/calls" ]; } && ok "BACKUP_PUSH_IN_VM refused before touching the VM" || bad "push guard (rc=$rc, calls=$(wc -l <"$T/calls"))"
# no bearer -> refuse, no VM contact
: >"$T/calls"
PATH="$T/stub:$PATH" HOME="$T/h0" sh "$V/test-a2z.sh" "$T/a2z-out" >"$T/nob.out" 2>&1; rc=$?
{ [ "$rc" -ne 0 ] && [ ! -s "$T/calls" ]; } && ok "missing bearer refused without touching the VM" || bad "missing bearer not refused (rc=$rc)"
# the plan never contains secret values: put a canary in the passphrase + bearer files, it must not show anywhere
mkdir -p "$T/h1/.tokens"; printf 'CANARY-pass-77\n' >"$T/h1/.tokens/.vm"; printf 'CANARY-bearer-88\n' >"$T/h1/.tokens/.boot"
PATH="$T/stub:$PATH" HOME="$T/h1" A2Z_DRY_RUN=1 sh "$V/test-a2z.sh" "$T/a2z-out" >"$T/canary.out" 2>&1
grep -q 'CANARY' "$T/canary.out" && bad "dry run printed a secret value" || ok "dry run prints file state only, never contents"

# ---- 2b. fresh-backup step: plan, tolerance, never downloads, VM-host guard -----------------------------------------------
grep -q 'bak run learnings works databases history home' "$T/dry.out" && grep -q 'bak push' "$T/dry.out" && grep -q 'r2-size' "$T/dry.out" && ok "dry run plans the fresh-backup step (sets, push, r2-size)" || bad "dry-run lacks the fresh-backup step"
grep -q 'bak run [a-z ]*downloads' "$T/dry.out" && bad "dry run would run the downloads set" || ok "downloads set is never in the plan"
A2Z_DRY_RUN=1 A2Z_FRESH_BACKUP=0 sh "$V/test-a2z.sh" "$T/a2z-out" 2>&1 | grep -q 'DISABLED' && ok "A2Z_FRESH_BACKUP=0 disables the step in the plan" || bad "A2Z_FRESH_BACKUP=0 not reflected"
mkdir -p "$T/h2/.tokens"; printf 'x\n' >"$T/h2/.tokens/.vm"; printf 'x\n' >"$T/h2/.tokens/.boot"
printf '#!/bin/sh\necho "bak $*" >>"%s/bakcalls"\ncase "$*" in "run works") exit 1 ;; esac\nexit 0\n' "$T" >"$T/stub/bak"; chmod +x "$T/stub/bak"
printf '#!/bin/sh\nexit 0\n' >"$T/stub/systemd-detect-virt"; chmod +x "$T/stub/systemd-detect-virt"   # the HOST claims to be a VM
: >"$T/calls"; : >"$T/bakcalls"
PATH="$T/stub:$PATH" HOME="$T/h2" sh "$V/test-a2z.sh" "$T/a2z-out2" >"$T/vmhost.out" 2>&1; rc=$?
{ [ "$rc" -ne 0 ] && grep -q 'virtual machine' "$T/vmhost.out" && [ ! -s "$T/bakcalls" ] && [ ! -s "$T/calls" ]; } && ok "host that is itself a VM: backup step refused, no bak/ssh/virsh call" || bad "VM-host guard (rc=$rc, bak calls=$(wc -l <"$T/bakcalls"))"
printf '#!/bin/sh\nexit 1\n' >"$T/stub/systemd-detect-virt"   # a real host
: >"$T/calls"; : >"$T/bakcalls"
PATH="$T/stub:$PATH" HOME="$T/h2" sh "$V/test-a2z.sh" "$T/a2z-out3" >"$T/fb.out" 2>&1; rc=$?
exp="bak run learnings
bak run works
bak run databases
bak run history
bak run home
bak push
bak status
bak r2-size"
[ "$(cat "$T/bakcalls")" = "$exp" ] && ok "fresh backup runs learnings works databases history home, then push, status, r2-size, in order" || bad "bak calls: $(tr '\n' ';' <"$T/bakcalls")"
grep -q 'downloads' "$T/bakcalls" && bad "downloads was run" || ok "downloads never run"
grep -q 'bak run works: refused/failed' "$T/fb.out" && ok "a failed set is logged and the step continues" || bad "failed set not tolerated"
grep -q 'snapshot-revert' "$T/calls" && ok "after the backup step the run proceeds to the VM revert" || bad "run did not reach the revert"
: >"$T/calls"; : >"$T/bakcalls"
PATH="$T/stub:$PATH" HOME="$T/h2" A2Z_FRESH_BACKUP=0 sh "$V/test-a2z.sh" "$T/a2z-out4" >/dev/null 2>&1
[ ! -s "$T/bakcalls" ] && ok "A2Z_FRESH_BACKUP=0 runs no bak command" || bad "bak called with the step disabled"

# ---- 3. pty feeder -------------------------------------------------------------------------------------------------------
if command -v python3 >/dev/null 2>&1; then
  F="python3 -I $V/pty-feed.py"
  printf 'Dummy-Pass-9f3kQ\n' >"$T/pw"; chmod 600 "$T/pw"
  $F --log "$T/feed.log" --timeout 20 --answer 'passphrase[^:]*:\s*$' "$T/pw" -- sh -c 'printf "Enter passphrase: "; read x; echo got:$x; exit 3' >"$T/feed.out" 2>&1; rc=$?
  [ "$rc" -eq 3 ] && ok "feeder passes the child's exit status" || bad "feeder rc=$rc (want 3)"
  grep -q 'got:' "$T/feed.out" && ok "feeder answered the prompt (child saw input)" || bad "child never got an answer"
  if grep -q 'Dummy-Pass-9f3kQ' "$T/feed.out" "$T/feed.log"; then bad "feeder leaked the passphrase (stdout or log)"; else ok "feeder scrubs the passphrase from stdout and --log (tty echo)"; fi
  grep -q 'got:\*\*\*' "$T/feed.out" && ok "scrubbed value replaced by ***" || bad "no *** marker in output"
  # a secret that arrives in two reads must still be scrubbed
  printf 'SplitSecret-42\n' >"$T/pw2"
  $F --timeout 20 --answer 'zzz-never' "$T/pw2" -- sh -c 'printf "xx Split"; sleep 1; printf "Secret-42 yy\n"' >"$T/split.out" 2>&1
  { ! grep -q 'SplitSecret-42' "$T/split.out" && ! grep -q 'Split' "$T/split.out"; } && ok "secret split across two reads is scrubbed" || bad "split secret leaked: $(cat "$T/split.out")"
  # a prefix of the secret that never completes is released, not held forever
  $F --timeout 20 --answer 'zzz-never' "$T/pw2" -- sh -c 'printf "end Split"; sleep 1' >"$T/pref.out" 2>&1
  grep -q 'end Split' "$T/pref.out" && ok "a non-completing secret prefix is flushed" || bad "prefix swallowed"
  # a wrong passphrase must not loop: answered 3 times at most, then the timeout ends it
  $F --timeout 4 --max-tries 3 --answer 'passphrase[^:]*:\s*$' "$T/pw" -- sh -c 'n=0; while :; do printf "Enter passphrase: "; read x; n=$((n+1)); echo "[try $n]"; done' >"$T/tries.out" 2>&1; rc=$?
  n=$(grep -c '\[try ' "$T/tries.out")
  { [ "$n" -eq 3 ] && [ "$rc" -eq 124 ]; } && ok "feeder answers at most 3 times then stops (rc 124 on timeout)" || bad "tries=$n rc=$rc"
  # abort-on: an unexpected OTP prompt ends the run
  $F --timeout 20 --abort-on 'Authenticator code' -- sh -c 'printf "Authenticator code: "; sleep 30' >"$T/abort.out" 2>&1; rc=$?
  [ "$rc" -eq 125 ] && ok "abort pattern stops the command (rc 125)" || bad "abort rc=$rc"
  # the secret is read from a file inside the feeder, so it is in neither our argv nor the child's environment
  $F --timeout 20 --answer 'zzz-never' "$T/pw" -- sh -c 'env; cat /proc/$PPID/cmdline | tr "\0" " "' >"$T/env.out" 2>&1
  grep -q 'Dummy-Pass' "$T/env.out" && bad "secret visible in child env or feeder argv" || ok "secret absent from child env and feeder argv"
  # the secret printed right before the child errors, is killed, times out or is aborted must be scrubbed on those paths too
  for mode in err kill timeout abort; do
    case $mode in
      err) cmd='printf "boot says Dummy-Pass-9f3kQ\n"; echo "fatal: Dummy-Pass-9f3kQ" >&2; exit 1'; want=1; extra='' ;;
      kill) cmd='printf "token=Dummy-Pass-9f3kQ\n"; kill -9 $$'; want=137; extra='' ;;
      timeout) cmd='printf "hang Dummy-Pass-9f3kQ Dummy-Pa"; sleep 30'; want=124; extra='--timeout 2' ;;
      abort) cmd='printf "Dummy-Pass-9f3kQ Authenticator code: "; sleep 30'; want=125; extra='--abort-on Authenticator.code' ;;
    esac
    rm -f "$T/p-$mode.log"
    # shellcheck disable=SC2086
    $F --log "$T/p-$mode.log" --timeout 20 $extra --answer 'zzz-never' "$T/pw" -- sh -c "$cmd" >"$T/p-$mode.out" 2>&1; rc=$?
    [ "$rc" -eq "$want" ] && ok "feeder $mode path: exit status $want" || bad "feeder $mode path rc=$rc (want $want)"
    if grep -q 'Dummy-Pass-9f3kQ' "$T/p-$mode.out" "$T/p-$mode.log" 2>/dev/null; then bad "feeder $mode path leaked the secret"; else ok "feeder $mode path: secret scrubbed from stdout and log"; fi
    grep -q 'Dummy-Pa' "$T/p-$mode.out" "$T/p-$mode.log" 2>/dev/null && [ "$mode" != timeout ] && bad "feeder $mode path leaked a partial secret"
  done
  # missing/empty secret file is a hard error
  : >"$T/empty"; $F --answer 'x' "$T/empty" -- true >/dev/null 2>&1 && bad "empty secret file accepted" || ok "empty secret file rejected"
else skip "python3 missing: feeder tests"; fi

# ---- 4. guest-status.sh: finished vs pending vs stuck ----------------------------------------------------------------
gs() { XDG_STATE_HOME=$T/st HOME=$T/st-home STUCK_SECS=1800 sh "$V/guest-status.sh"; }
val() { printf '%s\n' "$1" | sed -n "s/^$2=//p"; }
mkdir -p "$T/st/dotfiles" "$T/st/bak" "$T/st-home"
o=$(gs); [ "$(val "$o" tier2)" = none ] && [ "$(val "$o" final)" = 0 ] && ok "no tier2.status -> none, not final" || bad "empty state: $o"
printf 'state=running\nunit=foreground\nlog=%s\n' "$T/st/dotfiles/t2.log" >"$T/st/dotfiles/tier2.status"; : >"$T/st/dotfiles/t2.log"
o=$(gs); [ "$(val "$o" tier2)" = running ] && [ "$(val "$o" final)" = 0 ] && ok "fresh running status keeps waiting" || bad "running: $o"
touch -d '2 hours ago' "$T/st/dotfiles/tier2.status" "$T/st/dotfiles/t2.log"
o=$(gs); [ "$(val "$o" tier2)" = stuck ] && [ "$(val "$o" final)" = 1 ] && ok "running with status+log quiet > 30 min -> stuck (not forever)" || bad "stale running: $o"
MIN_EPOCH=$(( $(date +%s) + 100 )); o=$(MIN_EPOCH=$MIN_EPOCH gs); [ "$(val "$o" tier2)" = none ] && ok "MIN_EPOCH ignores a tier2.status left from before the run" || bad "MIN_EPOCH: $o"
printf 'state=done\nfailed=\n' >"$T/st/dotfiles/tier2.status"
printf 'state=running\npid=%s\n' "$$" >"$T/st/bak/adopt-works.status"
o=$(gs); [ "$(val "$o" adopt)" = pending ] && [ "$(val "$o" final)" = 0 ] && ok "tier2 done + adopt running (live pid) -> still pending" || bad "adopt pending: $o"
printf 'state=running\npid=999999\n' >"$T/st/bak/adopt-works.status"
o=$(gs); [ "$(val "$o" adopt)" = stuck ] && [ "$(val "$o" final)" = 1 ] && ok "adopt whose pid is gone -> stuck" || bad "adopt dead pid: $o"
printf 'state=starting\n' >"$T/st/bak/adopt-works.status"; touch -d '90 minutes ago' "$T/st/bak/adopt-works.status"
o=$(gs); [ "$(val "$o" adopt_stuck)" = works ] && ok "adopt starting with a stale mtime -> stuck" || bad "adopt stale starting: $o"
printf 'state=done\n' >"$T/st/bak/adopt-works.status"; printf 'state=failed\n' >"$T/st/bak/adopt-media.status"
o=$(gs); { [ "$(val "$o" final)" = 1 ] && [ "$(val "$o" adopt_failed)" = media ]; } && ok "adopts done/failed + tier2 done -> final, failed tag reported" || bad "adopt done: $o"
printf 'state=failed\nfailed=hypr apps\n' >"$T/st/dotfiles/tier2.status"
o=$(gs); { [ "$(val "$o" tier2)" = failed ] && [ "$(val "$o" tier2_failed)" = "hypr apps" ]; } && ok "tier2 failed= list is surfaced" || bad "tier2 failed: $o"

o=; printf 'state=running\npid=%s\n' "$$" >"$T/st/bak/adopt-works.status"; touch -d '90 minutes ago' "$T/st/bak/adopt-works.status"; rm -f "$T/st/bak/adopt-works.log"
o=$(gs); { [ "$(val "$o" adopt_stuck)" = works ] && [ "$(val "$o" final)" = 1 ]; } && ok "adopt with a LIVE pid but quiet > 30 min -> stuck, not pending until the timeout" || bad "live-pid stale adopt: $o"
rm -f "$T/st/bak/adopt-"*.status

# ---- 4b. A2Z verdict: failed modules / adopts block PASS; the push probe cannot match itself -------------------------------
. "$V/a2z-verdict.sh"
good() { T1=300 T1MAX=600 T2=done TEST_RC=0 PAR_RC=0 PUSH='' ST='tier2=done
tier2_failed=
adopt_failed=
adopt_stuck=' ; }
good; a2z_verdict; [ "$VERDICT" = PASS ] && ok "verdict: everything green -> PASS" || bad "verdict green: $VERDICT $WHY"
good; ST='tier2=done
tier2_failed=apps repos
adopt_failed=
adopt_stuck='; a2z_verdict; { [ "$VERDICT" = FAIL ] && printf '%s' "$WHY" | grep -q 'failed modules: apps repos'; } && ok "verdict: tier2 done with failed= modules -> FAIL" || bad "verdict failed modules: $VERDICT $WHY"
A2Z_ALLOW_FAILED="apps repos" a2z_verdict; [ "$VERDICT" = PASS ] && ok "verdict: A2Z_ALLOW_FAILED allows named modules" || bad "verdict allow list: $VERDICT $WHY"
A2Z_ALLOW_FAILED="apps" a2z_verdict; [ "$VERDICT" = FAIL ] && ok "verdict: a partly allowed list still FAILs" || bad "verdict partial allow"
good; ST='tier2=done
tier2_failed=
adopt_failed=media
adopt_stuck='; a2z_verdict; [ "$VERDICT" = FAIL ] && ok "verdict: failed adopt -> FAIL" || bad "verdict adopt failed"
good; ST='tier2=done
tier2_failed=
adopt_failed=
adopt_stuck=works'; a2z_verdict; [ "$VERDICT" = FAIL ] && ok "verdict: stuck adopt -> FAIL" || bad "verdict adopt stuck"
good; T1=700; a2z_verdict; [ "$VERDICT" = FAIL ] && ok "verdict: tier 1 over the limit -> FAIL" || bad "verdict tier1"
good; PUSH='bak-push.timer '; a2z_verdict; [ "$VERDICT" = FAIL ] && ok "verdict: VM able to push -> FAIL" || bad "verdict push"
if command -v pgrep >/dev/null 2>&1; then
  mkdir -p "$T/pstub"; printf '#!/bin/sh\nexit 1\n' >"$T/pstub/systemctl"; chmod +x "$T/pstub/systemctl"
  out=$(PATH="$T/pstub:$PATH" sh -c "$A2Z_PUSH_CHECK"); ext=$(pgrep -f '[b]ak push' || true)   # ext: a real push on THIS host (a timer may be running one) is not a self-match
  if [ -z "$out" ]; then ok "push probe does not match its own shell (no false failure)"
  elif [ -n "$ext" ]; then skip "a real 'bak push' is running on this host right now; self-match check not conclusive"
  else bad "push probe self-matched: $out"; fi
  ctl=$(sh -c 'pgrep -f "bak push" >/dev/null 2>&1 && echo SELF'); [ "$ctl" = SELF ] && ok "control: the naive pgrep pattern does self-match" || skip "control did not self-match here"
  sh -c "sleep 20; : bak push" & bp=$!; sleep 1
  out=$(PATH="$T/pstub:$PATH" sh -c "$A2Z_PUSH_CHECK"); kill "$bp" 2>/dev/null; wait "$bp" 2>/dev/null
  case $out in *bak-push-running*) ok "push probe still sees a real running 'bak push'" ;; *) bad "push probe missed a real bak push ($out)" ;; esac
else skip "pgrep missing: push probe tests"; fi

# ---- 5. clone-parity table logic on two fake homes -------------------------------------------------------------------
if command -v git >/dev/null 2>&1; then
  P=$V/clone-parity.sh
  mkh() { # dir: a minimal restored home
    h=$1; mkdir -p "$h/Works/p1/src" "$h/Works/p1/node_modules/dep" "$h/Documents" "$h/.tokens" "$h/.ssh" "$h/dotfiles/pkg/.config/foo" "$h/.config"
    printf 'hello\n' >"$h/Works/p1/src/a.txt"; printf 'dep\n' >"$h/Works/p1/node_modules/dep/i.js"; printf 'doc\n' >"$h/Documents/d.md"
    printf 'K=v\n' >"$h/Works/p1/.env"; : >"$h/.tokens/.github"; : >"$h/.ssh/id_ed25519"
    : >"$h/dotfiles/pkg/.config/foo/rc"; ln -s ../dotfiles/pkg/.config/foo "$h/.config/foo"
    git -C "$h/Works/p1" init -q . && git -C "$h/Works/p1" remote add origin https://user:SECRET-TOKEN@example.com/o/p1.git
    git -C "$h/Works/p1" add src/a.txt && git -C "$h/Works/p1" -c user.name=t -c user.email=t@example.com commit -q -m c
    mkdir -p "$h/Works/nr" && git -C "$h/Works/nr" init -q . && : >"$h/Works/nr/f"
  }
  mkh "$T/hostA"; cp -a "$T/hostA" "$T/hostB"
  # cp -a keeps the relative symlink; the repo is byte-identical, so HEAD etc. are equal
  man() { HOME=$1 PARITY_SKIP="e f g h" sh "$P" --manifest 2>/dev/null; }
  man "$T/hostA" >"$T/A.mf"; man "$T/hostB" >"$T/B.mf"
  grep -q "^m${TAB}end${TAB}1\$" "$T/A.mf" && ok "manifest is complete (end marker)" || bad "manifest incomplete"
  grep -q 'SECRET-TOKEN' "$T/A.mf" && bad "manifest leaked remote credentials" || ok "remote URL userinfo stripped from the manifest"
  grep -q 'node_modules' "$T/A.mf" && bad "node_modules not excluded from the file list" || ok "dependency dirs excluded like restic's excludes.txt"
  grep -q "^b${TAB}Works/p1/src/a.txt${TAB}size=6;mtime=[0-9.]*\$" "$T/A.mf" && ok "file list carries relative path + size + mtime" || bad "file entry missing"
  grep -q "^a${TAB}Works/p1${TAB}remote=https://example.com/o/p1.git;" "$T/A.mf" && ok "repo row: stripped remote, branch, counts" || bad "repo row wrong: $(grep "^a${TAB}Works/p1" "$T/A.mf")"
  grep -q "^d${TAB}.config/foo${TAB}pkg/.config/foo\$" "$T/A.mf" && ok "stow link normalised to a path inside dotfiles" || bad "stow row wrong"
  PARITY_SKIP="e f g h" PARITY_ALLOW=/dev/null sh "$P" --compare "$T/A.mf" "$T/B.mf" "$T/o1" >"$T/o1.out" 2>&1; rc=$?
  { [ "$rc" -eq 0 ] && grep -q 'RESULT=PASS' "$T/o1.out"; } && ok "identical homes -> PASS (rc 0)" || bad "identical homes: rc=$rc $(tail -n 4 "$T/o1.out")"
  [ -s "$T/o1/parity.txt" ] && ok "parity.txt written" || bad "no parity.txt"
  grep -q '^WARN  a ' "$T/o1.out" && grep -q 'no remote configured' "$T/o1/parity.txt" && ok "repo without a remote -> WARN, not FAIL" || bad "no-remote repo not WARNed"
  # now diverge the guest: size change, missing file, remote change, dirty file, extra file, link retarget, missing .env
  printf 'hello world\n' >"$T/hostB/Works/p1/src/a.txt"; rm "$T/hostB/Documents/d.md"
  git -C "$T/hostB/Works/p1" remote set-url origin https://example.com/o/other.git
  printf 'x' >"$T/hostB/Works/p1/dirty.txt"; printf 'extra\n' >"$T/hostB/Documents/extra.md"
  rm "$T/hostB/.config/foo"; ln -s ../dotfiles/pkg/.config/other "$T/hostB/.config/foo"; rm "$T/hostB/Works/p1/.env"
  man "$T/hostB" >"$T/B2.mf"
  PARITY_SKIP="e f g h" PARITY_ALLOW=/dev/null sh "$P" --compare "$T/A.mf" "$T/B2.mf" "$T/o2" >"$T/o2.out" 2>&1; rc=$?
  [ "$rc" -ne 0 ] && grep -q 'RESULT=FAIL' "$T/o2.out" && ok "differing guest -> FAIL (non-zero rc)" || bad "diverged homes did not FAIL (rc=$rc)"
  R=$T/o2/parity.txt
  grep -q 'Works/p1/src/a.txt: size differs (host=6 guest=12' "$R" && ok "reason: size differs with both values" || bad "no size reason"
  grep -q 'Documents/d.md: missing on guest' "$R" && ok "reason: missing on guest" || bad "no missing reason"
  grep -q 'Works/p1: remote differs' "$R" && ok "reason: repo remote differs" || bad "no remote reason"
  grep -q 'Works/p1: dirty differs (host=[0-9]* guest=[0-9]*)' "$R" && ok "reason: dirty count differs" || bad "no dirty reason"
  grep -q 'WARN  Documents/extra.md: only on guest' "$R" && ok "file only on guest -> WARN" || bad "extra file not WARN"
  grep -q 'FAIL  .config/foo: link target differs' "$R" && ok "reason: stow link target differs" || bad "no stow reason"
  grep -q 'FAIL  env:Works/p1/.env: missing on guest' "$R" && ok "reason: .env missing on guest" || bad "no env reason"
  grep -q '^FAIL  a ' "$R" && grep -q '^FAIL  b ' "$R" && grep -q '^PASS  e\|^SKIP  e' "$R" && ok "per-section status lines" || bad "status lines wrong"
  # an allow-list entry downgrades a difference to ALLOW and, alone, passes
  mkdir -p "$T/hostC"; cp -a "$T/hostA/." "$T/hostC/"; printf 'extra\n' >"$T/hostC/Documents/gone.md"
  man "$T/hostC" >"$T/C.mf"
  printf 'b Documents/gone.md   # test\n' >"$T/allow"
  PARITY_SKIP="e f g h" PARITY_ALLOW="$T/allow" sh "$P" --compare "$T/C.mf" "$T/A.mf" "$T/o3" >"$T/o3.out" 2>&1; rc=$?
  { [ "$rc" -eq 0 ] && grep -q 'ALLOW Documents/gone.md' "$T/o3/parity.txt"; } && ok "parity-allow entry -> ALLOW, run passes" || bad "allow list (rc=$rc)"
  PARITY_SKIP="e f g h" PARITY_ALLOW=/dev/null sh "$P" --compare "$T/C.mf" "$T/A.mf" "$T/o4" >/dev/null 2>&1 && bad "same difference without the allow entry should FAIL" || ok "same difference without the allow entry FAILs"
  # an incomplete manifest (ssh died midway) must FAIL loudly, not read as "everything missing"
  head -n 5 "$T/B.mf" >"$T/trunc.mf"
  PARITY_SKIP="e f g h" PARITY_ALLOW=/dev/null sh "$P" --compare "$T/A.mf" "$T/trunc.mf" "$T/o5" >"$T/o5.out" 2>&1 && bad "truncated manifest passed" || { grep -q 'incomplete' "$T/o5.out" && ok "truncated manifest FAILs as incomplete"; }
  # robustness: a missing tool is a WARN, never a crash
  mkdir -p "$T/farm"; for c in sh awk sed tr id date dirname cat head grep sort wc; do p=$(command -v "$c") && ln -sf "$p" "$T/farm/$c"; done
  PATH="$T/farm" HOME="$T/hostA" PARITY_SKIP="a b c d f g h" "$(command -v sh)" "$P" --manifest >"$T/E.mf" 2>/dev/null
  grep -q "^e${TAB}!ERR:${TAB}mise not installed" "$T/E.mf" && grep -q "^m${TAB}end${TAB}1\$" "$T/E.mf" && ok "mise missing -> probe note in the manifest, run completes" || bad "mise-missing manifest: $(cat "$T/E.mf" | head -n 3)"
  PARITY_SKIP="a b c d f g h" PARITY_ALLOW=/dev/null sh "$P" --compare "$T/E.mf" "$T/E.mf" "$T/o6" >"$T/o6.out" 2>&1; rc=$?
  { [ "$rc" -eq 0 ] && grep -q '^WARN  e ' "$T/o6.out"; } && ok "missing tool on both sides -> WARN section, rc 0" || bad "missing tool: rc=$rc"
  # remote URLs: no credentials in userinfo, query strings or token-looking path segments
  mkdir -p "$T/hostU/Works"
  i=0; for u in 'https://tok:SECRETPW@example.com/o/r.git?access_token=QSECRET99&x=1' 'https://example.com/ghp_PATSECRET0123456789/r.git' \
      'https://example.com/0123456789abcdef0123456789abcdef0123/r.git' 'https://example.com/o/r.git#fragSECRET' 'git@example.com:o/ok-repo.git'; do
    i=$((i + 1)); git -C "$T/hostU/Works" init -q "r$i" && git -C "$T/hostU/Works/r$i" remote add origin "$u"
  done
  HOME="$T/hostU" PARITY_SKIP="b c d e f g h" sh "$P" --manifest >"$T/U.mf" 2>/dev/null
  if grep -q 'SECRETPW\|QSECRET99\|PATSECRET\|0123456789abcdef\|fragSECRET\|access_token' "$T/U.mf"; then bad "a credential survived the URL scrub: $(grep -o 'remote=[^;]*' "$T/U.mf" | tr '\n' ' ')"; else ok "URL scrub drops userinfo, ?query, #fragment and token-looking path segments"; fi
  grep -q 'remote=https://example.com/o/r.git;' "$T/U.mf" && grep -q 'remote=git@example.com:o/ok-repo.git;' "$T/U.mf" && ok "URL scrub keeps the host and ordinary repo path" || bad "URL scrub mangled normal remotes"
  # allow list is narrow: a lib32-vulkan-radeon difference is by design, an unrelated lib32-foo one is a FAIL
  { printf 'm\thome\t/h\n'; printf 'g\tlib32-vulkan-radeon\tinstalled\ng\tlib32-foo\tinstalled\ng\tcurl\tinstalled\n'; printf 'm\tend\t1\n'; } >"$T/gh.mf"
  { printf 'm\thome\t/g\n'; printf 'g\tcurl\tinstalled\n'; printf 'm\tend\t1\n'; } >"$T/gg.mf"
  PARITY_SKIP="a b c d e f h" sh "$P" --compare "$T/gh.mf" "$T/gg.mf" "$T/o7" >"$T/o7.out" 2>&1; rc=$?
  { [ "$rc" -ne 0 ] && grep -q 'FAIL  lib32-foo: missing on guest' "$T/o7/parity.txt" && grep -q 'ALLOW lib32-vulkan-radeon' "$T/o7/parity.txt"; } \
    && ok "default allow list: lib32-vulkan-radeon ALLOW, unrelated lib32-foo still FAILs" || bad "lib32 allow narrowness (rc=$rc): $(grep lib32 "$T/o7/parity.txt")"
  # a failing manifest generator must fail the run, with no stale manifest left to compare
  mkdir -p "$T/o8" "$T/stub2" "$T/h8"; printf 'g\tcurl\tinstalled\nm\tend\t1\n' >"$T/o8/guest.manifest"; printf 'old\n' >"$T/o8/host.manifest"
  printf '#!/bin/sh\ncat >/dev/null\nexit 255\n' >"$T/stub2/ssh"; chmod +x "$T/stub2/ssh"
  PATH="$T/stub2:$PATH" HOME="$T/h8" PARITY_GUEST=x@y PARITY_SKIP="a b c d e f g h" sh "$P" "$T/o8" >"$T/o8.out" 2>&1; rc=$?
  { [ "$rc" -ne 0 ] && grep -q 'guest manifest generation/ssh failed' "$T/o8.out" && [ ! -s "$T/o8/guest.manifest" ]; } && ok "ssh failure -> parity FAILs, stale manifest removed" || bad "ssh failure not fatal (rc=$rc): $(tail -n 3 "$T/o8.out")"
  printf '#!/bin/sh\ncat >/dev/null\nprintf "m\\thome\\t/g\\n"\nexit 0\n' >"$T/stub2/ssh"
  PATH="$T/stub2:$PATH" HOME="$T/h8" PARITY_GUEST=x@y PARITY_SKIP="a b c d e f g h" sh "$P" "$T/o8" >"$T/o8.out" 2>&1; rc=$?
  { [ "$rc" -ne 0 ] && grep -q 'incomplete' "$T/o8.out"; } && ok "partial guest manifest (no end marker) -> FAIL" || bad "partial manifest not fatal (rc=$rc)"
  # --- tolerances learned from the first live run: dependencies, venvs, dirty trees, files newer than the works backup
  mf() { printf 'm\thome\t/x\n'; [ -z "${2:-}" ] || printf 'm\tworks_epoch\t%s\n' "$2"; cat "$1"; printf 'm\tend\t1\n'; }
  printf 'g\tllvm\tinstalled\ng\tgone-pkg\tinstalled\ng\tzsh\tinstalled\ng\tlib32-foo\tinstalled\ng\tlib32-vulkan-radeon\tinstalled\n' >"$T/gh.raw"
  printf 'g\tcurl\tinstalled\nq\tllvm\t1\nq\tcurl\t1\n' >"$T/gg.raw"
  mf "$T/gh.raw" >"$T/gh2.mf"; mf "$T/gg.raw" >"$T/gg2.mf"
  PARITY_SKIP="a b c d e f h" sh "$P" --compare "$T/gh2.mf" "$T/gg2.mf" "$T/o9" >/dev/null 2>&1; R=$T/o9/parity.txt
  grep -q 'WARN  llvm: present as a dependency' "$R" && ok "package installed only as a dependency -> WARN, not FAIL" || bad "dependency not WARN: $(grep llvm "$R")"
  grep -q 'FAIL  gone-pkg: missing on guest' "$R" && ok "package truly absent on the guest still FAILs" || bad "absent package not FAIL"
  grep -q 'ALLOW zsh' "$R" && ok "zsh is on the allow list" || bad "zsh not allowed"
  grep -q 'FAIL  lib32-foo' "$R" && grep -q 'ALLOW lib32-vulkan-radeon' "$R" && ok "unrelated lib32-foo still FAILs next to the allowed lib32-vulkan-radeon" || bad "lib32 narrowness"
  # venv dirs ignored; mtime vs the works snapshot decides WARN or FAIL
  printf 'b\tWorks/x/.venv-workers/lib/a.py\tsize=5;mtime=100.5\nb\tWorks/x/venv/b.py\tsize=5;mtime=100.5\nb\tWorks/new.txt\tsize=5;mtime=2000.1\nb\tWorks/old.txt\tsize=5;mtime=500.9\nb\tWorks/grew.txt\tsize=9;mtime=3000.0\nb\tWorks/same.txt\tsize=1;mtime=1.0\n' >"$T/bh.raw"
  printf 'b\tWorks/grew.txt\tsize=4;mtime=1.0\nb\tWorks/same.txt\tsize=1;mtime=9999.0\n' >"$T/bg.raw"
  mf "$T/bh.raw" 1000 >"$T/bh.mf"; mf "$T/bg.raw" "" >"$T/bg.mf"
  PARITY_SKIP="a c d e f g h" PARITY_ALLOW=/dev/null sh "$P" --compare "$T/bh.mf" "$T/bg.mf" "$T/o10" >/dev/null 2>&1; rc=$?; R=$T/o10/parity.txt
  grep -q 'venv' "$R" && bad ".venv/venv files still compared" || ok ".venv-* and venv dirs are excluded from the file comparison"
  grep -q 'WARN  Works/new.txt: newer than the last works backup' "$R" && ok "host file newer than the works snapshot -> WARN" || bad "newer file not WARN"
  grep -q 'FAIL  Works/old.txt: missing on guest' "$R" && ok "missing file older than the snapshot -> FAIL" || bad "old missing file not FAIL"
  grep -q 'WARN  Works/grew.txt: changed after the last works backup' "$R" && ok "size change on a file newer than the snapshot -> WARN" || bad "newer changed file not WARN"
  grep -q 'same.txt' "$R" && bad "equal sizes with different mtimes were reported" || ok "mtime alone is never a difference"
  [ "$rc" -ne 0 ] && ok "the old missing file keeps the run FAILed" || bad "run passed despite an old missing file"
  # repos: a dirty-count difference alone is WARN (rc 0); branch / remote / .git differences are FAIL
  printf 'a\tWorks/r\tremote=https://e/x.git;branch=main;git=1;dirty=3;unpushed=0\n' >"$T/rh.raw"
  printf 'a\tWorks/r\tremote=https://e/x.git;branch=main;git=1;dirty=0;unpushed=0\n' >"$T/rg.raw"
  mf "$T/rh.raw" "" >"$T/rh.mf"; mf "$T/rg.raw" "" >"$T/rg.mf"
  PARITY_SKIP="b c d e f g h" PARITY_ALLOW=/dev/null sh "$P" --compare "$T/rh.mf" "$T/rg.mf" "$T/o11" >"$T/o11.out" 2>&1; rc=$?
  { [ "$rc" -eq 0 ] && grep -q 'WARN  Works/r: dirty differs' "$T/o11/parity.txt"; } && ok "dirty-only repo difference -> WARN, run passes" || bad "dirty-only (rc=$rc)"
  sed 's/branch=main/branch=dev/' "$T/rg.raw" >"$T/rg2.raw"; mf "$T/rg2.raw" "" >"$T/rg2.mf"
  PARITY_SKIP="b c d e f g h" PARITY_ALLOW=/dev/null sh "$P" --compare "$T/rh.mf" "$T/rg2.mf" "$T/o12" >/dev/null 2>&1 && bad "branch difference passed" || ok "differing HEAD branch -> FAIL"
  # PARITY_SKIP shows as SKIP
  grep -q '^SKIP  e ' "$T/o1.out" && ok "PARITY_SKIP sections print as SKIP" || bad "no SKIP line"
else skip "git missing: parity tests"; fi

# ---- 6. guest-disk.sh: grows only when needed, enforces the free-space minimum, wired into every revert script -----
GD=$V/guest-disk.sh
mkdir -p "$T/gd/bin"
cat >"$T/gd/bin/virsh" <<'EOS'
#!/bin/sh
# stub: `virsh -c qemu:///system domblkinfo VM vda` -> capacity from $GD_CAP ; `blockresize` is recorded
case " $* " in
  *" domblkinfo "*) printf 'Capacity:       %s\nAllocation:     1\nPhysical:       1\n' "$GD_CAP" ;;
  *" blockresize "*) echo "blockresize $*" >>"$GD_CALLS" ;;
esac
EOS
cat >"$T/gd/bin/ssh" <<'EOS'
#!/bin/sh
# stub guest: swallow the script on stdin, record that it was sent, answer with $GD_GUEST_RC
cat >/dev/null; echo "ssh $*" >>"$GD_CALLS"; echo "guest-disk: root has ${GD_FREE:-50} GB free (need 20)"; exit "${GD_GUEST_RC:-0}"
EOS
chmod +x "$T/gd/bin/virsh" "$T/gd/bin/ssh"
gd() { : >"$T/gd/calls"; env PATH="$T/gd/bin:$PATH" GD_CALLS="$T/gd/calls" VIRSH="virsh" "$@"; }
gd env GD_CAP=64424509440 sh "$GD" tester@1.2.3.4 >"$T/gd/o1" 2>&1; r1=$?
if [ "$r1" = 0 ] && grep -q "blockresize.* vda 100G" "$T/gd/calls" && grep -q "60 GB -> 100 GB" "$T/gd/o1"; then ok "guest-disk: a 60 GB disk is grown to 100 GB and the guest is told to extend"; else bad "guest-disk grow ($r1): $(cat "$T/gd/calls" "$T/gd/o1" 2>/dev/null | tr '\n' ' ')"; fi
gd env GD_CAP=107374182400 sh "$GD" tester@1.2.3.4 >"$T/gd/o2" 2>&1
if grep -q blockresize "$T/gd/calls"; then bad "guest-disk: resized an already 100 GB disk"; else ok "guest-disk: an already big disk is not resized again (idempotent)"; fi
gd env GD_CAP=107374182400 GD_GUEST_RC=4 sh "$GD" tester@1.2.3.4 >"$T/gd/o3" 2>&1; r3=$?
[ "$r3" = 4 ] && ok "guest-disk: under the free-space minimum the script fails (rc 4, so a2z refuses to install)" || bad "guest-disk: min-free rc $r3"
gd env GD_CAP=107374182400 VM_DISK_GB=abc sh "$GD" tester@1.2.3.4 >/dev/null 2>&1; r4=$?
[ "$r4" = 2 ] && ok "guest-disk: a non-numeric size is rejected" || bad "guest-disk: bad size rc $r4"
gd env GD_CAP=107374182400 sh "$GD" >/dev/null 2>&1; r5=$?
[ "$r5" = 2 ] && ok "guest-disk: needs a user@host argument" || bad "guest-disk: usage rc $r5"
miss=''; for f in test-golden.sh run-golden-migration-e2e.sh launch-golden-migration-test.sh test-a2z.sh; do grep -q 'guest-disk.sh' "$V/$f" || miss="$miss $f"; done
[ -z "$miss" ] && ok "guest-disk.sh runs after every revert (golden test, e2e, launcher, a2z)" || bad "guest-disk.sh missing in:$miss"
grep -q 'refusing to run the installer' "$V/test-a2z.sh" && ok "a2z refuses to install when the guest has too little free space" || bad "a2z has no free-space refusal"
grep -q 'VM_DISK_GB:-100' "$V/create-golden.sh" && ok "create-golden.sh defaults to a 100 GB disk" || bad "create-golden.sh still 60 GB"

[ "$fail" -eq 0 ] && echo "vmrig: all checks passed"
exit "$fail"

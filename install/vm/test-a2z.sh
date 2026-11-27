#!/bin/sh
# A to Z, unattended: the real one-liner on the golden VM from a reverted snapshot, then tests and clone parity.
#
#   install/vm/test-a2z.sh [outdir]          (default /tmp/a2z-out)
#
#   0. (default on, A2Z_FRESH_BACKUP=0 disables) on the HOST: `bak run` learnings works databases history home (each tolerant), then
#      `bak push`, printing sizes and `bak r2-size`: the clone then starts from a fresh backup. `downloads` is never run here.
#      Refused when the host is itself a VM. A2Z_BACKUP_SETS overrides the list.
#   1. revert SNAPSHOT (default fresh-spice) --running, wait for ssh, set guest clock + timezone (guest-tz.sh), grow the disk (guest-disk.sh)
#   2. copy ONLY the bearer ~/.tokens/.boot into the guest (mode 600, over ssh stdin, never argv)
#   3. run `curl -fsSL https://boot.levantarlabs.com | sh` in the guest over `ssh -tt`, driven by pty-feed.py: it types the
#      bundle passphrase (host file ~/.tokens/.vm) at the age prompt, and the sudo password if one is ever asked
#      (the guest has NOPASSWD, so normally none). Nothing secret is in argv, env or any log: the feeder scrubs it.
#   4. wait for tier 2 (tier2.status state=done|failed) and the background `bak adopt` restores (guest-status.sh)
#   5. TEST_TIER=all install/test.sh on the guest, then clone-parity.sh (host vs guest)
#   6. outdir/{tier1.seconds,main.rc-equivalent,test.out,test.rc,parity.txt,tier2.status,summary.txt}; last line PASS|FAIL
#      PASS only if tier 1 <= TIER1_MAX_SECONDS, tier2 state=done with an empty failed= list (minus A2Z_ALLOW_FAILED, default empty),
#      no failed/stuck adopt, test rc 0, parity rc 0 and the VM cannot push.
#
# Env:
#   GOLDEN=omarchy-golden  VM_USER=tester  SNAPSHOT=fresh-spice  NO_REVERT=1 (use the running VM as is)
#   A2Z_PASSPHRASE_FILE=~/.tokens/.vm            bundle passphrase (first line); never printed
#   A2Z_SUDO_PASSWORD_FILE=~/.tokens/.vm_golden_password   only used if the guest ever asks for a sudo password
#   A2Z_USE_PASSPHRASE_FILE=1   instead of the pty answering the age prompt, copy the passphrase to a 0600 file in the guest
#                               and set BOOT_PASSPHRASE_FILE for the one-liner (shredded afterwards)
#   A2Z_TIMEOUT=5400            seconds for the one-liner + tier 2 + adopts together
#   A2Z_POLL=30                 seconds between status polls
#   A2Z_ALLOW_FAILED="mod ..."  tier-2 modules whose failure is by design (default: none)
#   TIER1_MAX_SECONDS=600       PARITY_SKIP="..." sections for clone-parity.sh
#   A2Z_BOOT_URL=https://boot.levantarlabs.com
#   A2Z_SHUTDOWN=1              `virsh shutdown` the VM at the end (never destroy; never the Omarchy shutdown menu)
#   A2Z_DRY_RUN=1               print the plan and exit; touches neither virsh nor ssh
#
# NEVER use the Omarchy shutdown menu inside this VM: it runs `bak push` before powering off, with the restored real R2 keys.
set -eu
HERE=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
VM=${GOLDEN:-omarchy-golden}; VM_USER=${VM_USER:-tester}; SNAP=${SNAPSHOT:-fresh-spice}
OUT=${1:-/tmp/a2z-out}
PPFILE=${A2Z_PASSPHRASE_FILE:-$HOME/.tokens/.vm}
SUDOFILE=${A2Z_SUDO_PASSWORD_FILE:-$HOME/.tokens/.vm_golden_password}
BEARER=$HOME/.tokens/.boot
BOOT_URL=${A2Z_BOOT_URL:-https://boot.levantarlabs.com}
TMO=${A2Z_TIMEOUT:-5400}; POLL=${A2Z_POLL:-30}; T1MAX=${TIER1_MAX_SECONDS:-600}
GPP='$HOME/.cache/.a2z-bundle-pass'   # guest path of the passphrase file in the BOOT_PASSPHRASE_FILE route (expanded by the guest shell)
C="virsh -c qemu:///system"
SSHO="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o LogLevel=ERROR -o ConnectTimeout=8"
. "$HERE/a2z-verdict.sh"
log() { printf '%s %s\n' "$(date +%T)" "$*"; }
die() { printf 'test-a2z: %s\n' "$*" >&2; exit "${2:-2}"; }
fileinfo() { if [ -r "$1" ]; then echo "readable"; else echo "MISSING or unreadable"; fi; }  # never the content

if [ "${A2Z_DRY_RUN:-0}" = 1 ]; then
  cat <<EOF
A2Z DRY RUN (no virsh, no ssh, nothing is read or written on the VM)
  vm=$VM user=$VM_USER snapshot=$SNAP out=$OUT timeout=${TMO}s poll=${POLL}s
  0. $( [ "${A2Z_FRESH_BACKUP:-1}" = 0 ] && echo "fresh backup: DISABLED (A2Z_FRESH_BACKUP=0)" || echo "fresh backup on the HOST (refused if the host is a VM): bak run ${A2Z_BACKUP_SETS:-learnings works databases history home} (each tolerant; never downloads), bak push, then bak status + bak r2-size" )
  1. virsh snapshot-revert $VM $SNAP --running; wait for an IPv4 + ssh; guest-tz.sh (clock + timezone); guest-disk.sh (grow the disk to ${VM_DISK_GB:-100} GB, need >= ${VM_MIN_FREE_GB:-20} GB free)
  2. guard: the guest must be a VM (systemd-detect-virt); refuse if BACKUP_PUSH_IN_VM / FIRST_BACKUP_IN_VM is set here
  3. copy the bearer $BEARER ($(fileinfo "$BEARER")) to the guest ~/.tokens/.boot (dir 700, file 600) over ssh stdin
  4. one-liner: ssh -tt guest 'curl -fsSL $BOOT_URL | sh' under pty-feed.py
       passphrase prompt answered from $PPFILE ($(fileinfo "$PPFILE")), never echoed; route: $( [ "${A2Z_USE_PASSPHRASE_FILE:-0}" = 1 ] && echo "BOOT_PASSPHRASE_FILE in the guest (shredded afterwards)" || echo "pty feeder" )
       sudo password prompt (only if it ever appears) from $SUDOFILE ($(fileinfo "$SUDOFILE"))
  5. poll guest-status.sh every ${POLL}s until tier2.status is done|failed and no adopt-*.status is pending (stuck > 30 min counts as stuck)
  6. guest: TEST_TIER=all sh ~/dotfiles/install/test.sh ; host: clone-parity.sh $OUT ${PARITY_SKIP:+(skip: $PARITY_SKIP)}
  7. always: delete the bearer (and any passphrase file) from the guest; A2Z_SHUTDOWN=${A2Z_SHUTDOWN:-0} (virsh shutdown only)
  8. write $OUT/{tier1.seconds,main.rc-equivalent,test.out,test.rc,parity.txt,tier2.status,summary.txt}
     PASS only if tier 1 <= ${T1MAX}s, tier2 state=done and no failed modules/adopts (A2Z_ALLOW_FAILED), test rc 0, parity rc 0 and the VM cannot push
EOF
  exit 0
fi

# ---- safety --------------------------------------------------------------------------------------------------
[ -z "${BACKUP_PUSH_IN_VM:-}${FIRST_BACKUP_IN_VM:-}" ] || die "BACKUP_PUSH_IN_VM / FIRST_BACKUP_IN_VM is set: the restored VM would be allowed to push to the real R2 remote. Unset it."
[ -r "$BEARER" ] || die "no bearer at $BEARER (needed for the unattended bundle fetch)"
[ -r "$PPFILE" ] || die "no passphrase file at $PPFILE (A2Z_PASSPHRASE_FILE)"
command -v python3 >/dev/null 2>&1 || die "python3 missing (pty feeder)"
mkdir -p "$OUT"; chmod 700 "$OUT" 2>/dev/null || true
cat <<'EOF'
REMINDER: this VM carries the real restored R2 keys. Never use the Omarchy shutdown menu inside it (it runs `bak push`).
          This script only ever stops the VM with `virsh shutdown` (A2Z_SHUTDOWN=1).
EOF

# ---- 0. fresh backup on the HOST -------------------------------------------------------------------------------------
if [ "${A2Z_FRESH_BACKUP:-1}" != 0 ]; then
  if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --quiet; then
    die "the host is itself a virtual machine: refusing to back up and push from it (A2Z_FRESH_BACKUP=0 to skip the step)" 6
  fi
  command -v bak >/dev/null 2>&1 || die "bak not found: cannot refresh the backup the clone restores from (A2Z_FRESH_BACKUP=0 to skip)" 6
  log "fresh backup on the host: ${A2Z_BACKUP_SETS:-learnings works databases history home}"
  for _set in ${A2Z_BACKUP_SETS:-learnings works databases history home}; do
    case $_set in downloads) log "skip: downloads needs 'bak downloads-accept'"; continue ;; esac
    if bak run "$_set" >>"$OUT/fresh-backup.log" 2>&1; then log "  bak run $_set: ok"; else log "  bak run $_set: refused/failed (rc=$?), continuing (see $OUT/fresh-backup.log)"; fi
  done
  bak push >>"$OUT/fresh-backup.log" 2>&1 || die "bak push failed: the clone would restore from a stale R2 backup (see $OUT/fresh-backup.log)" 7
  log "bak push: ok"
  { bak status 2>&1 | grep -E '^  (learnings|works|databases|history|home|tabs|browsers|media):|last successful push|R2:|local repository' || true; echo "--- bak r2-size"; bak r2-size 2>&1 || true; } | tee -a "$OUT/fresh-backup.log" | sed 's/^/  /'
fi

GUEST=''
gssh() { ssh $SSHO "$GUEST" "$@"; }
cleanup() {
  _rc=$?; trap - EXIT INT TERM
  if [ -n "$GUEST" ]; then
    # always: the bearer and any passphrase file leave the guest (best effort, shred when present)
    gssh 'for f in "$HOME/.tokens/.boot" "$HOME/.cache/.a2z-bundle-pass"; do [ -e "$f" ] && { shred -u "$f" 2>/dev/null || rm -f "$f"; }; done; true' >/dev/null 2>&1 \
      && log "guest: bearer and passphrase file removed" || log "WARN: could not remove the bearer from the guest: delete ~/.tokens/.boot there by hand"
    if [ "${A2Z_SHUTDOWN:-0}" = 1 ]; then log "virsh shutdown $VM"; $C shutdown "$VM" >/dev/null 2>&1 || true; fi
  fi
  exit "$_rc"
}
trap cleanup EXIT INT TERM
trap 'exit 143' TERM; trap 'exit 130' INT

# ---- 1. revert + ssh -------------------------------------------------------------------------------------------
if [ "${NO_REVERT:-0}" != 1 ]; then log "revert $VM -> $SNAP (--running)"; $C snapshot-revert "$VM" "$SNAP" --running; fi
IP=''; for _ in $(seq 1 60); do IP=$($C domifaddr "$VM" 2>/dev/null | awk '/ipv4/{sub("/.*","",$4);print $4;exit}'); [ -n "$IP" ] && break; sleep 3; done
[ -n "$IP" ] || die "no VM ip" 3
GUEST=$VM_USER@$IP
OK=''; for _ in $(seq 1 60); do gssh true 2>/dev/null && { OK=1; break; }; sleep 3; done
[ -n "$OK" ] || die "ssh to $IP never became ready" 4
sh "$HERE/guest-tz.sh" "$GUEST" || true
sh "$HERE/guest-disk.sh" "$GUEST" || die "the guest has less than ${VM_MIN_FREE_GB:-20} GB free (or the disk could not be grown): refusing to run the installer" 7
gssh 'systemd-detect-virt --quiet' || die "the guest does not look like a VM: refusing to restore real keys onto it" 5
START=$(gssh 'date +%s')
log "guest $GUEST ready (epoch $START)"

# ---- 2. bearer ---------------------------------------------------------------------------------------------------
gssh 'umask 077; mkdir -p "$HOME/.tokens" "$HOME/.cache" && chmod 700 "$HOME/.tokens" && cat >"$HOME/.tokens/.boot" && chmod 600 "$HOME/.tokens/.boot"' <"$BEARER"
log "bearer copied (600)"
RPASS=''; if [ "${A2Z_USE_PASSPHRASE_FILE:-0}" = 1 ]; then
  gssh 'umask 077; cat >"$HOME/.cache/.a2z-bundle-pass"' <"$PPFILE"; RPASS="BOOT_PASSPHRASE_FILE=$GPP "
  log "passphrase file route: BOOT_PASSPHRASE_FILE set for the one-liner"
fi

# ---- 3. the one-liner ------------------------------------------------------------------------------------------------
DEADLINE=$(( $(date +%s) + TMO ))
# Both routes keep the passphrase answer: with BOOT_PASSPHRASE_FILE honoured the prompt never appears and the rule stays idle;
# with an installer that predates it, the feeder still types the passphrase. (The feeder also uses the file to scrub it.)
set -- python3 -I "$HERE/pty-feed.py" --log "$OUT/oneliner.log" --timeout "$TMO" --max-tries 3 \
  --abort-on 'Authenticator code \(or a backup phrase\)' --answer 'passphrase[^:]*:\s*$' "$PPFILE"
[ -r "$SUDOFILE" ] && set -- "$@" --answer '\[sudo\] password for [^:]*:\s*$' "$SUDOFILE"
log "one-liner: curl -fsSL $BOOT_URL | ${RPASS:+BOOT_PASSPHRASE_FILE=... }sh   (pty feeder; log $OUT/oneliner.log)"
set +e
# the pipe's right side gets the env (BOOT_PASSPHRASE_FILE); the guest shell expands $HOME
# shellcheck disable=SC2086
"$@" -- ssh $SSHO -tt "$GUEST" "curl -fsSL '$BOOT_URL' | ${RPASS}sh" >/dev/null
ONE_RC=$?
set -e
log "one-liner returned rc=$ONE_RC"

# ---- 4. tier 2 + adopts ---------------------------------------------------------------------------------------------------
ST=''; none=0
while :; do
  S=$(gssh "MIN_EPOCH=$START STUCK_SECS=1800 sh -s" <"$HERE/guest-status.sh" 2>/dev/null) || S=''
  if [ -n "$S" ]; then
    ST=$S
    case $(printf '%s\n' "$S" | sed -n 's/^final=//p') in 1) break ;; esac
    t2=$(printf '%s\n' "$S" | sed -n 's/^tier2=//p')
    # the one-liner is over and tier 2 never wrote a status: nothing is coming
    if [ "$t2" = none ]; then none=$((none + 1)); [ "$none" -ge 20 ] && { log "no tier2.status appeared after the one-liner"; break; }; else none=0; fi
  fi
  [ "$(date +%s)" -lt "$DEADLINE" ] || { log "A2Z_TIMEOUT (${TMO}s) reached while waiting"; break; }
  sleep "$POLL"
done
T2=$(printf '%s\n' "$ST" | sed -n 's/^tier2=//p'); [ -n "$T2" ] || T2=unknown
log "tier2=$T2 adopt=$(printf '%s\n' "$ST" | sed -n 's/^adopt=//p')"
printf '%s\n' "$ST" >"$OUT/guest-status.txt"
for a in adopt_pending adopt_stuck adopt_failed tier2_failed; do v=$(printf '%s\n' "$ST" | sed -n "s/^$a=//p"); [ -z "$v" ] || log "$a: $v"; done
gssh 'cat "${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/tier2.status" 2>/dev/null' >"$OUT/tier2.status" || true
gssh 'for f in "${XDG_STATE_HOME:-$HOME/.local/state}"/bak/adopt-*.status; do [ -r "$f" ] && { echo "== $(basename "$f")"; cat "$f"; }; done 2>/dev/null' >"$OUT/adopt.status" || true

# ---- tier 1 time ---------------------------------------------------------------------------------------------------------
gssh 'd=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles; l=$(ls -t "$d"/bootstrap-*.log 2>/dev/null | head -n 1); [ -n "$l" ] && cat "$l"' >"$OUT/guest-bootstrap.log" 2>/dev/null || true
T1=$(sed -n 's/.*time: tier 1 total \([0-9]*\)s.*/\1/p' "$OUT/guest-bootstrap.log" | tail -n 1)
echo "tier-1 seconds: ${T1:-unknown} (target <= $T1MAX)" >"$OUT/tier1.seconds"
sed -n 's/.*time: \([A-Za-z0-9_-]*\) end [0-9:]* \([0-9]*\)s.*/\2 \1/p' "$OUT/guest-bootstrap.log" | sort -rn | head -5 | sed 's/^/  slowest: /' >>"$OUT/tier1.seconds"
cat "$OUT/tier1.seconds"
{ echo "oneliner_rc=$ONE_RC"; echo "tier2_state=$T2"; echo "tier2_failed=$(printf '%s\n' "$ST" | sed -n 's/^tier2_failed=//p')"
  if [ "$ONE_RC" = 0 ] && [ "$T2" = done ]; then echo "rc=0"; else echo "rc=1"; fi; } >"$OUT/main.rc-equivalent"

# ---- 5. tests + parity ----------------------------------------------------------------------------------------------------
log "install/test.sh on the guest (TEST_TIER=all)"
set +e
gssh 'cd ~/dotfiles && TEST_TIER=all sh ~/dotfiles/install/test.sh' >"$OUT/test.out" 2>&1; echo $? >"$OUT/test.rc"
log "clone-parity"
PARITY_GUEST=$GUEST sh "$HERE/clone-parity.sh" "$OUT" >"$OUT/parity.out" 2>&1; PAR_RC=$?
set -e
tail -n 12 "$OUT/parity.out" 2>/dev/null | sed 's/^/  /'
# the VM must not be able to push: no push timer / shutdown-push unit enabled, no push in flight
PUSH=$(gssh "$A2Z_PUSH_CHECK" 2>/dev/null || echo "unknown")
TEST_RC=$(cat "$OUT/test.rc")

# ---- 6. verdict -----------------------------------------------------------------------------------------------------------
{
  echo "a2z summary  vm=$VM snapshot=$SNAP at=$(date -u +%FT%TZ)"
  echo "one-liner rc: $ONE_RC"
  echo "tier 1: ${T1:-unknown}s (max $T1MAX)"
  echo "tier 2: $T2 failed=[$(printf '%s\n' "$ST" | sed -n 's/^tier2_failed=//p')]"
  echo "adopts: $(printf '%s\n' "$ST" | sed -n 's/^adopt=//p') pending=[$(printf '%s\n' "$ST" | sed -n 's/^adopt_pending=//p')] stuck=[$(printf '%s\n' "$ST" | sed -n 's/^adopt_stuck=//p')] failed=[$(printf '%s\n' "$ST" | sed -n 's/^adopt_failed=//p')]"
  echo "test.sh rc: $TEST_RC"
  echo "parity rc: $PAR_RC"
  echo "push guard: ${PUSH:-ok}"
} >"$OUT/summary.txt"
a2z_verdict
echo "$VERDICT${WHY:+ -$WHY}" | tee -a "$OUT/summary.txt"
echo "out: $OUT"
[ "$VERDICT" = PASS ]

#!/usr/bin/env bash
# After launch-golden-migration-test.sh: poll guest until backup stack is live, then cert.
#   install/vm/wait-golden-install-and-cert.sh [outdir]
#
set -euo pipefail
HERE=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
OUT=${1:-/tmp/golden-migration-e2e}
VM=${GOLDEN:-omarchy-golden}
C="virsh -c qemu:///system"
VM_USER=${VM_USER:-tester}
LOG="$OUT/wait-cert.log"
mkdir -p "$OUT"
exec >>"$LOG" 2>&1

log() { printf '%s %s\n' "$(date -u +%FT%TZ)" "$*"; }

SSH=(ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes)

guest_ready() {
  "${SSH[@]}" -o ConnectTimeout=8 "${VM_USER}@${IP}" "$@"
}

# restic and bak must exist (the restore ran), but `bak status` exiting 0 is NOT a signal here: a VM has no local
# snapshots and never pushes, so it never turns green.
backup_tools_present() {
  guest_ready 'command -v restic >/dev/null 2>&1 && command -v bak >/dev/null 2>&1'
}

# guest-status.sh (run on the guest) reads tier2.status and every bak adopt-*.status: final=1 once tier 2 is
# done|failed|stuck and no adopt is still pending. A starting|running state whose status AND log files have been quiet
# for 30 min (STUCK_SECS), or whose process is gone, is reported as stuck instead of being waited on forever.
guest_state() {
  guest_ready "STUCK_SECS=${STUCK_SECS:-1800} sh -s" <"$HERE/guest-status.sh"
}

IP=''
for _ in $(seq 1 120); do
  IP=$($C domifaddr "$VM" 2>/dev/null | awk '/ipv4/{sub("/.*","",$4);print $4;exit}' || true)
  [ -n "$IP" ] && guest_ready true 2>/dev/null && break
  sleep 5
done
[ -n "$IP" ] || { log "error: ssh never ready"; exit 2; }
log "ssh ready $IP"

ST=''
for _ in $(seq 1 240); do
  ST=$(guest_state 2>/dev/null) || ST=''
  if [ -n "$ST" ] && [ "$(printf '%s\n' "$ST" | sed -n 's/^final=//p')" = 1 ]; then
    log "tier 2 / adopts settled: $(printf '%s' "$ST" | tr '\n' ' ')"
    backup_tools_present 2>/dev/null || { log "error: restic/bak missing on the guest, the restore stack was never installed; not certifying"; exit 4; }
    ONELINER_DONE=1 NO_REVERT=1 "$HERE/run-golden-migration-e2e.sh" "$OUT"
    exit $?
  fi
  [ -z "$ST" ] || log "waiting: $(printf '%s' "$ST" | grep -E '^(tier2|adopt|adopt_pending)=' | tr '\n' ' ')"
  sleep 30
done
log "timeout: tier 2 / adopts not settled after 120 minutes: $(printf '%s' "$ST" | tr '\n' ' ')"
exit 3

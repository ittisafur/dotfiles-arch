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

backup_stack_ready() {
  guest_ready 'command -v restic >/dev/null 2>&1 && command -v bak >/dev/null 2>&1 && bak status >/dev/null 2>&1'
}

# Background restores (browsers/works/media) must be finished before certifying, or tabs look missing.
adopts_finished() {
  guest_ready 'st=$HOME/.local/state/bak; ls "$st"/adopt-*.status >/dev/null 2>&1 && ! grep -l "state=running" "$st"/adopt-*.status >/dev/null 2>&1 && ! pgrep -f "bak adopt" >/dev/null'
}

IP=''
for _ in $(seq 1 120); do
  IP=$($C domifaddr "$VM" 2>/dev/null | awk '/ipv4/{sub("/.*","",$4);print $4;exit}' || true)
  [ -n "$IP" ] && guest_ready true 2>/dev/null && break
  sleep 5
done
[ -n "$IP" ] || { log "error: ssh never ready"; exit 2; }
log "ssh ready $IP"

for _ in $(seq 1 240); do
  if backup_stack_ready 2>/dev/null && adopts_finished 2>/dev/null; then
    log "restic + bak status ok on guest; running cert"
    ONELINER_DONE=1 NO_REVERT=1 "$HERE/run-golden-migration-e2e.sh" "$OUT"
    exit $?
  fi
  sleep 30
done
log "timeout: backup stack not ready after 120 minutes"
exit 3
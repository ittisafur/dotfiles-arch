#!/usr/bin/env bash
# Golden-VM migration certification: revert to snapshot `fresh`, wait for SSH, optionally
# remind the operator to run the OTP one-liner with BACKUP_ADOPT, then run
# install/vm/check-browser-restore.sh on the guest over SSH.
#
# The one-liner cannot be automated (OTP / backup phrase). Run it inside the guest
# before step 3, or use ONELINER_DONE=1 after you have already completed it.
#
#   install/vm/run-golden-migration-e2e.sh [outdir]
#
# Env:
#   GOLDEN=omarchy-golden     VM name (libvirt)
#   VM_USER=tester            SSH user (password in ~/.tokens/.vm_golden_password)
#   ONELINER_DONE=1           skip the wait-for-operator step
#   NO_REVERT=1               do not snapshot-revert (VM already at fresh + running)
#   SKIP_SSH=1                only revert/start; no remote checks (debug)
#
set -euo pipefail

HERE=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -P -- "$HERE/../.." && pwd)
VM=${GOLDEN:-omarchy-golden}
C="virsh -c qemu:///system"
OUT=${1:-/tmp/golden-migration-e2e}
VM_USER=${VM_USER:-tester}
mkdir -p "$OUT"

log() { printf '%s\n' "$*" | tee -a "$OUT/run.log"; }
die() { log "error: $*"; exit 1; }

log "== golden migration e2e start $(date -u +%FT%TZ)"
log "vm=$VM user=$VM_USER out=$OUT"

if [ "${NO_REVERT:-0}" != 1 ]; then
  log "reverting to snapshot fresh --running"
  $C snapshot-revert "$VM" fresh --running || die "snapshot-revert failed"
else
  state=$($C dominfo "$VM" 2>/dev/null | awk -F': ' '/^State:/{gsub(/^ +| +$/,"",$2); print $2}' || true)
  if [ "$state" != "running" ]; then
    log "starting VM (NO_REVERT, was: ${state:-unknown})"
    $C start "$VM" || die "start failed"
  else
    log "VM already running (NO_REVERT)"
  fi
fi

IP=''
for _ in $(seq 1 90); do
  IP=$($C domifaddr "$VM" 2>/dev/null | awk '/ipv4/{sub("/.*","",$4);print $4;exit}' || true)
  [ -n "$IP" ] && break
  sleep 3
done
[ -n "$IP" ] || die "no guest IPv4 after wait"
log "guest ip=$IP"

SSH_OPTS=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=8)
SSH=(ssh "${SSH_OPTS[@]}" -o BatchMode=yes "${VM_USER}@${IP}")

OK=''
for _ in $(seq 1 90); do
  if "${SSH[@]}" true 2>/dev/null; then OK=1; break; fi
  sleep 3
done
[ -n "$OK" ] || die "ssh never ready (key in guest authorized_keys?)"

[ "${SKIP_SSH:-0}" = 1 ] && { log "SKIP_SSH: done"; exit 0; }

if [ "${ONELINER_DONE:-0}" != 1 ]; then
  log ""
  log "MANUAL STEP (in the guest desktop or ssh session):"
  log "  curl -fsSL https://boot.levantarlabs.com | sh"
  log "  Use OTP or backup phrase when prompted; ensure BACKUP_ADOPT restores learnings/works/browsers."
  log "  When install finishes and bak adopt completes, re-run:"
  log "    ONELINER_DONE=1 NO_REVERT=1 install/vm/run-golden-migration-e2e.sh $OUT"
  log ""
  if [ -t 0 ]; then
    read -r -p "Press Enter when the one-liner + adopt are done on the guest, or Ctrl-C to abort… " _ || true
  else
    die "non-interactive: set ONELINER_DONE=1 after running the one-liner on the guest"
  fi
fi

log "running check-browser-restore.sh on guest"
"${SSH[@]}" "sh -s" <"$HERE/check-browser-restore.sh" >"$OUT/guest-check.out" 2>&1 || true
cp -f "$OUT/guest-check.out" "$OUT/browser-restore-report.txt" 2>/dev/null || true
cat "$OUT/guest-check.out" | tee -a "$OUT/run.log"

if grep -q '^RESULT=pass' "$OUT/guest-check.out" 2>/dev/null; then
  log "RESULT=pass"
  exit 0
fi
log "RESULT=fail (see $OUT/guest-check.out)"
exit 1
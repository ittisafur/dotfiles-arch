#!/usr/bin/env bash
# Golden-VM migration certification: revert to snapshot `${SNAPSHOT:-fresh}`, wait for SSH, optionally
# remind the operator to run the OTP one-liner with BACKUP_ADOPT, then run
# install/vm/check-browser-restore.sh on the guest over SSH, read the guest's tier2.status (state=done, no failed= modules)
# and run install/vm/clone-parity.sh against the host. RESULT=pass only when all three pass.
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
#   SNAPSHOT=fresh            libvirt snapshot to revert to (e.g. fresh-spice)
#   NO_REVERT=1               do not snapshot-revert (VM already at fresh + running)
#   TIER1_MAX_SECONDS=600     target for the tier-1 time read from the guest installer log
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
  log "reverting to snapshot ${SNAPSHOT:-fresh} --running"
  $C snapshot-revert "$VM" "${SNAPSHOT:-fresh}" --running || die "snapshot-revert failed"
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
"$HERE/guest-tz.sh" "${VM_USER}@${IP}" || true
"$HERE/guest-disk.sh" "${VM_USER}@${IP}" || log "warn: guest disk not grown or under ${VM_MIN_FREE_GB:-20} GB free"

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

# Real tier-1 time of the one-liner: read the guest's installer log (module timings come from install/main.sh).
"${SSH[@]}" 'd=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles; l=$(ls -t "$d"/bootstrap-*.log 2>/dev/null | head -n 1); [ -n "$l" ] && cat "$l"; [ -r "$d/tier2.status" ] && { echo "--- tier2.status"; cat "$d/tier2.status"; }' >"$OUT/guest-bootstrap.log" 2>/dev/null || true
T1=$(sed -n 's/.*time: tier 1 total \([0-9]*\)s.*/\1/p' "$OUT/guest-bootstrap.log" | tail -n 1)
echo "tier-1 seconds: ${T1:-unknown} (target <= ${TIER1_MAX_SECONDS:-600})" | tee "$OUT/tier1.seconds" | tee -a "$OUT/run.log"
sed -n 's/.*time: \([a-z0-9-]*\) end [0-9:]* \([0-9]*\)s.*/\2 \1/p' "$OUT/guest-bootstrap.log" | sort -rn | head -5 | sed 's/^/  slowest: /' | tee -a "$OUT/run.log"
if [ -n "$T1" ] && [ "$T1" -gt "${TIER1_MAX_SECONDS:-600}" ]; then log "warn: tier 1 took ${T1}s, over the ${TIER1_MAX_SECONDS:-600}s target"; fi

log "running check-browser-restore.sh on guest"
"${SSH[@]}" "sh -s" <"$HERE/check-browser-restore.sh" >"$OUT/guest-check.out" 2>&1 || true
cp -f "$OUT/guest-check.out" "$OUT/browser-restore-report.txt" 2>/dev/null || true
cat "$OUT/guest-check.out" | tee -a "$OUT/run.log"

PASS_ALL=1
if grep -q '^RESULT=pass' "$OUT/guest-check.out" 2>/dev/null; then log "check-browser-restore: pass"; else log "check-browser-restore: FAIL (see $OUT/guest-check.out)"; PASS_ALL=0; fi

# Tier 2: the installer's own verdict. A module in failed= means the one-liner left something broken (main.sh's exit code is
# not what we look at: it is lost behind the detached tier-2 unit; tier2.status is the record).
"${SSH[@]}" 'cat "${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/tier2.status" 2>/dev/null' >"$OUT/tier2.status" 2>/dev/null || true
T2STATE=$(sed -n 's/^state=//p' "$OUT/tier2.status" | head -n 1); T2FAILED=$(sed -n 's/^failed=//p' "$OUT/tier2.status" | head -n 1)
PDFAILED=$(sed -n 's/^project_deps_failed=//p' "$OUT/tier2.status" | head -n 1)
log "tier2: state=${T2STATE:-absent} failed=[${T2FAILED}] project_deps_failed=[${PDFAILED}]"
if [ "$T2STATE" = done ] && [ -z "$T2FAILED" ]; then log "tier2: pass"; else log "tier2: FAIL (state=${T2STATE:-absent}, failed modules: ${T2FAILED:-none})"; PASS_ALL=0; fi

# Clone parity: host vs guest manifests (repos, files, secrets names, stow links, tools, units, packages, databases).
log "running clone-parity.sh (host vs guest)"
if PARITY_GUEST="${VM_USER}@${IP}" sh "$HERE/clone-parity.sh" "$OUT" >"$OUT/parity.out" 2>&1; then
  log "clone-parity: pass"
else
  log "clone-parity: FAIL (see $OUT/parity.txt)"; PASS_ALL=0
fi
{ grep -E "^(PASS|FAIL|WARN|SKIP|RESULT)" "$OUT/parity.out" || true; } | tee -a "$OUT/run.log"

if [ "$PASS_ALL" = 1 ]; then
  log "RESULT=pass"
  exit 0
fi
log "RESULT=fail (browser restore, tier 2 and clone parity must all pass; details above)"
exit 1

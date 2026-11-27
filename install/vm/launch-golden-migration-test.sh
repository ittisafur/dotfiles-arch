#!/usr/bin/env bash
# Revert the golden VM to `${SNAPSHOT:-fresh}`, open the Spice console and the boot web login page,
# and print where credentials live (paths only — never read token files).
#
#   /home/undefined/dotfiles/install/vm/launch-golden-migration-test.sh
#
set -euo pipefail

VM=${GOLDEN:-omarchy-golden}
C="virsh -c qemu:///system"
HERE=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
DOTFILES=$(CDPATH= cd -P -- "$HERE/../.." && pwd)

cat <<'EOF'
=== Credential locations (open these on the HOST; type into guest/browser) ===
  Golden VM user "tester" login (Hyprland/sudo):  ~/.tokens/.vm_golden_password
  Boot web UI password (app.boot.levantarlabs.com/login):  ~/.tokens/.vm
  OTP for one-liner + web login:  authenticator app OR backup phrase (not in ~/.tokens)
  Tabs/History decrypt (/unlock):  ~/.tokens/.browse_identity
  SSH to guest (after DHCP):  ssh tester@<guest-ip>
=============================================================================
EOF

log() { printf '%s\n' "$*"; }

log "Reverting $VM to snapshot ${SNAPSHOT:-fresh} (running)…"
$C snapshot-revert "$VM" "${SNAPSHOT:-fresh}" --running

IP=''
for _ in $(seq 1 90); do
  IP=$($C domifaddr "$VM" 2>/dev/null | awk '/ipv4/{sub("/.*","",$4);print $4;exit}' || true)
  [ -n "$IP" ] && break
  sleep 3
done
if [ -n "$IP" ]; then
  log "Guest IP: $IP  (ssh tester@$IP)"
  "$HERE/guest-tz.sh" "tester@$IP" || true   # the reverted snapshot is back on Africa/Abidjan
  "$HERE/guest-disk.sh" "tester@$IP" || log "warn: guest disk not grown or under ${VM_MIN_FREE_GB:-20} GB free (Omarchy Update needs 10 GB)"   # a revert is back to 60 GB
else
  log "Guest IP: not ready yet (check: virsh -c qemu:///system domifaddr $VM)"
fi

log ""
log "=== Inside the VM (console) ==="
log "  1. Log in if locked — password from ~/.tokens/.vm_golden_password"
log "  2. Terminal: curl -fsSL https://boot.levantarlabs.com | sh"
log "  3. Enter OTP or backup phrase, then secrets bundle passphrase when asked"
log "  4. Wait for install + bak adopt to finish"
log ""
log "=== When the one-liner is done on the guest ==="
log "  SNAPSHOT=${SNAPSHOT:-fresh} ONELINER_DONE=1 NO_REVERT=1 $DOTFILES/install/vm/run-golden-migration-e2e.sh /tmp/golden-migration-e2e"
log ""

CONSOLE="/usr/bin/python3 /usr/bin/virt-manager --connect qemu:///system --show-domain-console $VM"
if [ -x /usr/bin/python3 ] && command -v /usr/bin/virt-manager >/dev/null 2>&1; then
  log "Opening VM console: $CONSOLE"
  nohup $CONSOLE >/dev/null 2>&1 &
else
  log "virt-manager not found; open the console manually in virt-manager"
fi

LOGIN_URL='https://app.boot.levantarlabs.com/login'
if command -v xdg-open >/dev/null 2>&1; then
  log "Opening web login: $LOGIN_URL"
  xdg-open "$LOGIN_URL" >/dev/null 2>&1 || true
else
  log "Open in browser: $LOGIN_URL"
fi
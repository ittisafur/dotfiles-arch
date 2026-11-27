#!/bin/sh
# Tier 3 runner: revert golden libvirt VM to snapshot `${SNAPSHOT:-fresh}`, run installer + tests over SSH. Not run by the agent.
set -eu
HERE=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd); ROOT=$(CDPATH= cd -P -- "$HERE/../.." && pwd)
VM=${GOLDEN:-omarchy-golden}; C="virsh -c qemu:///system"; OUT=${1:-/tmp/dotfiles-vm3-out}; mkdir -p "$OUT"
$C snapshot-revert "$VM" "${SNAPSHOT:-fresh}" --running
IP=''; for _ in $(seq 1 60); do IP=$($C domifaddr "$VM" 2>/dev/null | awk '/ipv4/{sub("/.*","",$4);print $4;exit}'); [ -n "$IP" ] && break; sleep 3; done
[ -n "$IP" ] || { echo "no VM ip" >&2; exit 3; }
SSH="ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=5 ${VM_USER:-$USER}@$IP"
# a stale DHCP lease can answer domifaddr before the guest is up: wait until sshd really accepts the key
OK=''; for _ in $(seq 1 60); do $SSH true 2>/dev/null && { OK=1; break; }; sleep 3; done
[ -n "$OK" ] || { echo "ssh to $IP never became ready" >&2; exit 4; }
sh "$HERE/guest-tz.sh" "${VM_USER:-$USER}@$IP" || true
sh "$HERE/guest-disk.sh" "${VM_USER:-$USER}@$IP" || echo "warn: guest disk not grown or under ${VM_MIN_FREE_GB:-20} GB free" >&2
tar -C "$ROOT" --exclude='./.notes' --exclude='*.log' -cf - . | $SSH 'rm -rf ~/dotfiles; mkdir ~/dotfiles && tar -C ~/dotfiles -xf -'
set +e
# TIER=all: everything in the foreground, so the tests below see the finished install.
$SSH "cd ~/dotfiles && TIER=all FORCE=1 SKIP='${SKIP:-}' sh install/main.sh" >"$OUT/main.out" 2>&1; echo $? >"$OUT/main.rc"
T1=$(sed -n 's/.*time: tier 1 total \([0-9]*\)s.*/\1/p' "$OUT/main.out" | tail -n 1)
echo "tier-1 seconds: ${T1:-unknown} (target <= ${TIER1_MAX_SECONDS:-600})" | tee "$OUT/tier1.seconds"
if [ -n "$T1" ] && [ "$T1" -gt "${TIER1_MAX_SECONDS:-600}" ]; then echo "warn: tier 1 took ${T1}s, over the ${TIER1_MAX_SECONDS:-600}s target" >&2; fi
$SSH "cd ~/dotfiles && TEST_TIER=all sh install/test.sh" >"$OUT/test.out" 2>&1; echo $? >"$OUT/test.rc"
set -e
echo "main rc=$(cat "$OUT/main.rc") test rc=$(cat "$OUT/test.rc")"
[ "$(cat "$OUT/main.rc")" = 0 ] && [ "$(cat "$OUT/test.rc")" = 0 ]

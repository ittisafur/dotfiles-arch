#!/bin/bash
# Tier 2: boot the Arch cloud image under host qemu+KVM (real systemd), run installer + tests over SSH.
# Each run starts from a clean qcow2 overlay on top of an untouched base image (seconds, no sudo, no libvirt).
# Usage: install/vm/test-run.sh [outdir]      env: SKIP="mod ..."  VM_DIR=~/.cache/dotfiles-vm  VM_PORT=2222 KEEP=1 (leave VM running)
set -euo pipefail
HERE=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -P -- "$HERE/../.." && pwd)
VM_DIR=${VM_DIR:-$HOME/.cache/dotfiles-vm}
VM_PORT=${VM_PORT:-2222}
OUT=${1:-${TMPDIR:-/tmp}/dotfiles-vm2-out}
IMG_URL=${IMG_URL:-https://geo.mirror.pkgbuild.com/images/latest/Arch-Linux-x86_64-cloudimg.qcow2}
mkdir -p "$VM_DIR" "$OUT"
BASE="$VM_DIR/base.qcow2"; RUN="$VM_DIR/run.qcow2"; KEY="$VM_DIR/id_ed25519"; PID="$VM_DIR/qemu.pid"

[ -w /dev/kvm ] || { echo "no usable /dev/kvm" >&2; exit 2; }
[ -f "$BASE" ] || { [ -f "$VM_DIR/arch.qcow2" ] && mv "$VM_DIR/arch.qcow2" "$BASE" || curl -fL -o "$BASE" "$IMG_URL"; }
[ -f "$KEY" ] || ssh-keygen -q -t ed25519 -N '' -C dotfiles-vm -f "$KEY"

# cloud-init seed (NoCloud, volume label CIDATA)
SEED="$VM_DIR/seed"; rm -rf "$SEED"; mkdir -p "$SEED"
cat >"$SEED/meta-data" <<EOM
instance-id: dotfiles-vm-$(date +%s)
local-hostname: omarchy-test
EOM
cat >"$SEED/user-data" <<EOM
#cloud-config
users:
  - name: tester
    shell: /bin/bash
    sudo: "ALL=(ALL) NOPASSWD:ALL"
    ssh_authorized_keys:
      - $(cat "$KEY.pub")
write_files:
  - path: /usr/local/bin/omarchy
    permissions: "0755"
    encoding: b64
    content: $(base64 -w0 "$HERE/shim/omarchy")
  - path: /usr/local/bin/omarchy-stub
    permissions: "0755"
    encoding: b64
    content: $(base64 -w0 "$HERE/shim/omarchy-stub")
runcmd:
  - [ sh, -c, "ln -sf omarchy-stub /usr/local/bin/omarchy-default-terminal; ln -sf omarchy-stub /usr/local/bin/omarchy-state" ]
  - [ sh, -c, "pacman-key --init && pacman-key --populate archlinux; pacman -Sy --noconfirm --needed git stow base-devel uv nodejs npm" ]
  - [ touch, /var/lib/cloud/dotfiles-ready ]
EOM
xorriso -as mkisofs -quiet -V cidata -J -r -o "$VM_DIR/seed.iso" "$SEED" 2>/dev/null

stop_vm() { [ -f "$PID" ] && kill "$(cat "$PID")" 2>/dev/null || true; rm -f "$PID"; }
stop_vm; rm -f "$RUN"
qemu-img create -q -f qcow2 -b "$BASE" -F qcow2 "$RUN" 30G
qemu-system-x86_64 -enable-kvm -cpu host -smp "${VM_CPUS:-4}" -m "${VM_MEM:-6144}" \
  -drive file="$RUN",if=virtio -drive file="$VM_DIR/seed.iso",media=cdrom,readonly=on \
  -netdev user,id=n0,hostfwd=tcp:127.0.0.1:"$VM_PORT"-:22 -device virtio-net-pci,netdev=n0 \
  -display none -serial file:"$OUT/console.log" -daemonize -pidfile "$PID"
[ -z "${KEEP:-}" ] && trap stop_vm EXIT

SSH="ssh -i $KEY -p $VM_PORT -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=5 tester@127.0.0.1"
echo "waiting for ssh + cloud-init..."
for _ in $(seq 1 120); do $SSH 'test -f /var/lib/cloud/dotfiles-ready' 2>/dev/null && break; sleep 5; done
$SSH 'test -f /var/lib/cloud/dotfiles-ready' || { echo "VM never became ready; see $OUT/console.log" >&2; exit 3; }

echo "copying working tree (uncommitted changes included)..."
tar -C "$ROOT" --exclude='./.notes' --exclude='*.log' -cf - . | $SSH 'rm -rf ~/dotfiles; mkdir ~/dotfiles && tar -C ~/dotfiles -xf -'
$SSH 'mkdir -p ~/.tokens && printf "dummy-github-token\n" > ~/.tokens/.github && chmod 700 ~/.tokens && chmod 600 ~/.tokens/.github'
set +e
# TIER=all: everything in the foreground, so the tests below see the finished install.
$SSH "export PATH=\$HOME/.local/bin:\$PATH; cd ~/dotfiles && TIER=all FORCE=1 SKIP='${SKIP:-}' sh install/main.sh" >"$OUT/main.out" 2>&1; echo $? >"$OUT/main.rc"
T1=$(sed -n 's/.*time: tier 1 total \([0-9]*\)s.*/\1/p' "$OUT/main.out" | tail -n 1)
echo "tier-1 seconds: ${T1:-unknown} (target <= ${TIER1_MAX_SECONDS:-600})" | tee "$OUT/tier1.seconds"
if [ -n "$T1" ] && [ "$T1" -gt "${TIER1_MAX_SECONDS:-600}" ]; then echo "warn: tier 1 took ${T1}s, over the ${TIER1_MAX_SECONDS:-600}s target" >&2; fi
$SSH "export PATH=\$HOME/.local/bin:\$PATH; cd ~/dotfiles && TEST_TIER=all sh install/test.sh" >"$OUT/test.out" 2>&1; echo $? >"$OUT/test.rc"
$SSH 'cat /tmp/omarchy-shim.log' >"$OUT/omarchy-shim.log" 2>/dev/null
$SSH 'for f in /tmp/db-smoke*.out; do echo "## $f"; cat "$f"; done' >"$OUT/db-smoke.out" 2>/dev/null
$SSH 'cat ~/.local/state/dotfiles/bootstrap-*.log' >"$OUT/bootstrap.log" 2>/dev/null
set -e
echo "main rc=$(cat "$OUT/main.rc") test rc=$(cat "$OUT/test.rc")  (results in $OUT)"
[ "$(cat "$OUT/main.rc")" = 0 ] && [ "$(cat "$OUT/test.rc")" = 0 ]

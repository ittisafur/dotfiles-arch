#!/bin/sh
# Tier 3: create the golden Omarchy VM. You click through the Omarchy installer ONCE in virt-manager (~10 min),
# then enable sshd, add your pubkey and take the live snapshot `fresh`. Not run by the agent.
set -eu
VM=${VM:-omarchy-golden}
ISO=${OMARCHY_ISO:-$HOME/Downloads/omarchy.iso}
[ -f "$ISO" ] || { echo "missing ISO: $ISO" >&2; exit 1; }
# NOTE: no --tpm (94-virt.sh does not install swtpm)
virt-install --connect qemu:///system --name "$VM" --memory "${VM_RAM_MB:-12288}" --vcpus "${VM_CPUS:-10}" \
  --disk size=60,format=qcow2,bus=virtio --cdrom "$ISO" \
  --boot uefi --osinfo archlinux --graphics spice --video virtio \
  --network network=default,model=virtio
cat <<EOM
Next (inside the VM after the Omarchy install finishes):
  sudo systemctl enable --now sshd ; mkdir -p ~/.ssh ; echo '<host pubkey>' >> ~/.ssh/authorized_keys
Then on the host, snapshot while RUNNING (no LUKS prompt on revert):
  virsh -c qemu:///system snapshot-create-as $VM fresh --live
Run tests with: GOLDEN=$VM install/vm/test-golden.sh   (reverts to 'fresh', waits for ssh, runs main.sh + test.sh)
EOM

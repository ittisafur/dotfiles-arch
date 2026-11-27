#!/bin/sh
# After a snapshot revert: give the golden VM room. A revert recreates the disk layer at the size it had when the
# snapshot was taken (60 GB), and Omarchy's own Update needs >= 10 GB free, the installer + apps + AUR builds need far
# more. This (1) grows the virtual disk to VM_DISK_GB (sparse: the host only spends what the guest really uses),
# (2) extends the last partition and the filesystem inside the guest, (3) fails if less than VM_MIN_FREE_GB is free.
#   guest-disk.sh user@ip        env: GOLDEN=omarchy-golden  VM_DISK_GB=100  VM_MIN_FREE_GB=20  VIRSH="virsh -c qemu:///system"
# Safe to run repeatedly (a no-op when the disk is already big enough). Never touches data: only grows.
set -eu
VM=${GOLDEN:-omarchy-golden}; GB=${VM_DISK_GB:-100}; MIN=${VM_MIN_FREE_GB:-20}; C=${VIRSH:-virsh -c qemu:///system}
case "$GB$MIN" in *[!0-9]*) echo "guest-disk: VM_DISK_GB / VM_MIN_FREE_GB must be whole numbers" >&2; exit 2 ;; esac
[ -n "${1:-}" ] || { echo "usage: guest-disk.sh user@ip" >&2; exit 2; }
want=$((GB * 1073741824))
cur=$($C domblkinfo "$VM" vda 2>/dev/null | awk '/^Capacity:/{print $2}')
[ -n "$cur" ] || { echo "guest-disk: cannot read the size of $VM vda (is the VM running?)" >&2; exit 3; }
if [ "$cur" -lt "$want" ]; then
  $C blockresize "$VM" vda "${GB}G" >/dev/null || { echo "guest-disk: blockresize to ${GB}G failed" >&2; exit 3; }
  echo "guest-disk: virtual disk $((cur / 1073741824)) GB -> ${GB} GB"
fi
# Inside the guest: extend the root partition to the end of the disk and grow its filesystem (only grows).
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=8 -o LogLevel=ERROR "$1" \
  "sudo -n env MIN=$MIN sh -s" <<'GUEST'
set -eu
src=$(findmnt -n -o SOURCE / | sed 's/\[.*//')                       # /dev/vda2 (btrfs subvolume suffix stripped)
case "$src" in /dev/vd[a-z][0-9]) ;; *) echo "guest-disk: root is on $src, not a virtio partition: not growing" >&2; exit 0 ;; esac
disk=${src%[0-9]}; part=${src#"$disk"}
echo ", +" | sfdisk -N "$part" --no-reread --force "$disk" >/dev/null 2>&1 || true   # no free room => unchanged
partx -u "$disk" >/dev/null 2>&1 || true
case "$(findmnt -n -o FSTYPE /)" in
  btrfs) btrfs filesystem resize max / >/dev/null ;;
  ext4|ext3|ext2) resize2fs "$src" >/dev/null 2>&1 || true ;;
  xfs) xfs_growfs / >/dev/null 2>&1 || true ;;
esac
free=$(df -BG --output=avail / | tail -n 1 | tr -dc '0-9')
echo "guest-disk: root has ${free} GB free (need ${MIN})"
[ "$free" -ge "$MIN" ] || { echo "guest-disk: LESS THAN ${MIN} GB free after growing" >&2; exit 4; }
GUEST

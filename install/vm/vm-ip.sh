#!/bin/sh
# vm-ip.sh VM [URI]: print the guest's first non-loopback IPv4, exit 1 if none yet.
# Tries libvirt's DHCP lease table, then the qemu guest agent, then ARP: a VM reverted to a *running* snapshot keeps its
# address and never renews its lease, so after a host reboot the lease table can stay empty while the guest is up.
vm=$1; uri=${2:-qemu:///system}
for src in lease agent arp; do
  ip=$(virsh -c "$uri" domifaddr "$vm" --source "$src" 2>/dev/null | awk '/ipv4/ && $4 !~ /^127\./ {sub("/.*","",$4); print $4; exit}')
  [ -n "$ip" ] && { printf '%s\n' "$ip"; exit 0; }
done
exit 1

# shellcheck shell=sh
# KVM/libvirt host for the VM test rig (install/vm/). Idempotent; only needs the sudo password.
# Skip with SKIP="virt".

install_virt() {
  need_cmd omarchy

  for _p in qemu-desktop libvirt virt-install virt-manager dnsmasq edk2-ovmf; do
    _repo_add "$_p"
  done

  if [ -c /dev/kvm ]; then
    log "kvm: /dev/kvm present"
  else
    warn "no /dev/kvm (enable VT-x/AMD-V in firmware); VMs will be very slow"
  fi

  # Socket-activated libvirtd: starts on first use, no always-on daemon.
  if systemctl is-enabled libvirtd.socket >/dev/null 2>&1 &&
    systemctl is-active libvirtd.socket >/dev/null 2>&1; then
    log "libvirtd.socket enabled + active"
  else
    log "enabling libvirtd.socket"
    sudo systemctl enable --now libvirtd.socket || warn "failed: enable libvirtd.socket"
  fi

  _me=${USER:-$(id -un)}
  for _g in libvirt kvm; do
    getent group "$_g" >/dev/null 2>&1 || continue
    if getent group "$_g" | grep -qE "(^|[:,])${_me}(,|$)"; then
      log "user already in group: $_g"
    else
      log "adding $_me to group: $_g"
      sudo usermod -aG "$_g" "$_me" || warn "failed: usermod -aG $_g"
      _virt_relogin=1
    fi
  done
  if [ -n "${_virt_relogin:-}" ]; then
    warn "libvirt group applies after logout/login; until then bootstrap uses sudo virsh"
    if command -v omarchy-state >/dev/null 2>&1; then
      omarchy-state set reboot-required 2>/dev/null || true
    fi
  fi

  # Default NAT network (needed by virt-install --network network=default).
  if sudo virsh -c qemu:///system net-info default >/dev/null 2>&1; then
    sudo virsh -c qemu:///system net-autostart default >/dev/null 2>&1 || true
    if sudo virsh -c qemu:///system net-info default 2>/dev/null | grep -qE '^Active:\s+yes'; then
      log "libvirt network default active"
    else
      sudo virsh -c qemu:///system net-start default >/dev/null 2>&1 ||
        warn "could not start libvirt network default"
    fi
  else
    warn "libvirt network 'default' not defined yet (libvirtd may still be starting); re-run SKIP-free virt module"
  fi

  # ufw (Omarchy default: INPUT/FORWARD policy DROP) silently blocks guest DHCP/DNS and NAT forwarding on
  # libvirt's bridge, so VMs boot with no network. Open only what guests need.
  if command -v ufw >/dev/null 2>&1 && systemctl is-active --quiet ufw 2>/dev/null; then
    if grep -q 'virbr0' /etc/ufw/user.rules 2>/dev/null; then
      log "ufw: virbr0 rules present"
    else
      log "ufw: allowing libvirt guests (DHCP/DNS to host, NAT forwarding) on virbr0"
      sudo ufw allow in on virbr0 to any port 67 proto udp >/dev/null || warn "ufw: dhcp rule failed"
      sudo ufw allow in on virbr0 to any port 53 >/dev/null || warn "ufw: dns rule failed"
      sudo ufw route allow in on virbr0 >/dev/null || warn "ufw: route in rule failed"
      sudo ufw route allow out on virbr0 >/dev/null || warn "ufw: route out rule failed"
    fi
  fi

  # btrfs: disable copy-on-write for VM images (big qcow2 files fragment badly otherwise).
  _imgdir=/var/lib/libvirt/images
  if [ -d "$_imgdir" ] && [ "$(findmnt -no FSTYPE -T "$_imgdir" 2>/dev/null)" = "btrfs" ]; then
    if lsattr -d "$_imgdir" 2>/dev/null | cut -d' ' -f1 | grep -q C; then
      log "nocow already set on $_imgdir"
    else
      sudo chattr +C "$_imgdir" 2>/dev/null && log "nocow set on $_imgdir" || warn "chattr +C failed on $_imgdir"
    fi
  fi

  log "virt ready: virsh -c qemu:///system list --all ; virt-manager"
}

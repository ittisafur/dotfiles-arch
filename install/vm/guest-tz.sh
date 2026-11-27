#!/bin/sh
# Align the golden VM's timezone with the host's (Omarchy's ISO installer leaves it on Africa/Abidjan, and every
# snapshot revert brings that back). Display only: libvirt keeps the guest clock on UTC and TOTP uses UTC.
#   guest-tz.sh user@ip        env: VM_TZ=Asia/Dhaka overrides the host zone
set -eu
TZV=${VM_TZ:-$(timedatectl show -p Timezone --value)}
case "$TZV" in ''|*[!A-Za-z0-9_/+-]*) echo "guest-tz: refusing odd timezone '$TZV'" >&2; exit 1 ;; esac
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=8 -o LogLevel=ERROR "$1" \
  "sudo -n timedatectl set-timezone '$TZV'" && echo "guest timezone -> $TZV" || echo "warn: could not set guest timezone" >&2

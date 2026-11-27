#!/bin/sh
# After a snapshot revert, align the golden VM with the host: (1) the CLOCK (a memory snapshot resumes with the clock of
# the moment it was taken, which skews log timings, the 60 s passphrase window and the OTP clock check until NTP steps),
# (2) the TIMEZONE (Omarchy's ISO installer leaves Africa/Abidjan, and every revert brings that back; display only).
#   guest-tz.sh user@ip        env: VM_TZ=Asia/Dhaka overrides the host zone
set -eu
TZV=${VM_TZ:-$(timedatectl show -p Timezone --value)}
case "$TZV" in ''|*[!A-Za-z0-9_/+-]*) echo "guest-tz: refusing odd timezone '$TZV'" >&2; exit 1 ;; esac
ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o ConnectTimeout=8 -o LogLevel=ERROR "$1" \
  "sudo -n date -u -s @$(date +%s) >/dev/null && sudo -n timedatectl set-timezone '$TZV'" \
  && echo "guest clock + timezone -> $TZV" || echo "warn: could not set guest clock/timezone" >&2

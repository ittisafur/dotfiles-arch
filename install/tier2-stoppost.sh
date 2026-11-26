#!/bin/sh
# ExecStopPost safety net for the detached tier-2 unit (see launch_tier2 in main.sh).
# Usage: tier2-stoppost.sh <status-file> <unit> <log>
# When the unit ends without finish_tier2 having written state=done/failed (killed, crashed, set -e
# exit, OOM, timeout), mark tier 2 failed with systemd's $SERVICE_RESULT and send a critical notification.
# Never fails the unit itself.
st=${1:?status file}; unit=${2:-unknown}; log=${3:-}
state=$(sed -n 's/^state=//p' "$st" 2>/dev/null | head -n 1)
case "$state" in done|failed|failed\ *) exit 0 ;; esac
result=${SERVICE_RESULT:-unknown}
dir=$(dirname "$st")
mkdir -p "$dir" 2>/dev/null || exit 0
tmp=$(mktemp "$dir/.tier2.XXXXXX" 2>/dev/null) || exit 0
printf '%s\n' "state=failed (unit $result)" "unit=$unit" "log=$log" "finished=$(date '+%F %T')" \
  "previous_state=${state:-none}" "exit_code=${EXIT_CODE:-}" "exit_status=${EXIT_STATUS:-}" >"$tmp"
mv -f "$tmp" "$st"
if command -v notify-send >/dev/null 2>&1; then
  notify-send -u critical -a dotfiles "dotfiles: tier 2 stopped unexpectedly" \
    "unit $unit ended ($result) before finishing (was: ${state:-none}).
Re-run: TIER=2 ./install/main.sh
log: $log" 2>/dev/null || true
fi
exit 0

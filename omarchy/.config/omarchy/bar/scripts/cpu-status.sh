#!/bin/bash
# Omarchy bar: current CPU usage (delta of /proc/stat).
set -eu
state="${XDG_RUNTIME_DIR:-/tmp}/omarchy-cpu.prev"
read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
total=$((user + nice + system + idle + iowait + irq + softirq + steal))
idle_all=$((idle + iowait))

pct=0
if [[ -f $state ]]; then
  read -r prev_total prev_idle < "$state" || true
  dt=$((total - ${prev_total:-0}))
  di=$((idle_all - ${prev_idle:-0}))
  if (( dt > 0 )); then
    pct=$(( (100 * (dt - di)) / dt ))
  fi
fi
printf '%s %s\n' "$total" "$idle_all" > "$state"
printf '{"text":"󰍛 %s%%","tooltip":"CPU %s%% — click for btop"}\n' "$pct" "$pct"

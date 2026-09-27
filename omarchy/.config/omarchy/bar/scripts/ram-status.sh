#!/bin/bash
# Omarchy bar: RAM used as percent of MemTotal (cache counts as available).
set -eu
mem_total=0
mem_avail=0
while read -r key value _; do
  case "$key" in
    MemTotal:) mem_total=$value ;;
    MemAvailable:) mem_avail=$value ;;
  esac
done < /proc/meminfo

if (( mem_total <= 0 )); then
  printf '{"text":"󰘚 ?%%","tooltip":"RAM unavailable"}\n'
  exit 0
fi

used=$((mem_total - mem_avail))
pct=$(( (100 * used) / mem_total ))
used_gib=$(awk -v k="$used" 'BEGIN { printf "%.1f", k / 1024 / 1024 }')
total_gib=$(awk -v k="$mem_total" 'BEGIN { printf "%.1f", k / 1024 / 1024 }')

printf '{"text":"󰘚 %s%%","tooltip":"RAM %s%% (%sG / %sG) — click for btop"}\n' \
  "$pct" "$pct" "$used_gib" "$total_gib"

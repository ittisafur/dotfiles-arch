#!/bin/bash
# Omarchy bar: bak sync status (local snapshots + push to R2). Reads state files only: no restic, no network.
# Icon: syncing (a bak service is running), ok, stale (push or a snapshot is overdue), failed (a last run rc != 0).
set -u
S=${BAK_STATE_DIR:-$HOME/.local/state/bak}
now=$(date +%s)
age() { local t=${1:-}; [ -n "$t" ] || { printf 'never'; return; }; local s=$((now - t));
  if [ "$s" -ge 172800 ]; then printf '%sd' $((s/86400)); elif [ "$s" -ge 7200 ]; then printf '%sh' $((s/3600)); elif [ "$s" -ge 120 ]; then printf '%sm' $((s/60)); else printf '%ss' "$s"; fi; }
rd() { cat "$S/$1" 2>/dev/null || true; }

active=$(systemctl --user list-units --state=active,activating --no-legend 'bak-*.service' 2>/dev/null | awk '{print $1}' | sed 's/\.service//' | tr '\n' ' ')
tip=""; class=ok; icon="󰓦"; failed=0; stale=0
for tag in learnings tabs browsers works media; do
  ts=$(rd "last-$tag.ts"); rc=$(rd "last-$tag.rc")
  case $tag in learnings|tabs) lim=10800 ;; works|media) lim=172800 ;; *) lim=1209600 ;; esac
  mark=""
  if [ -n "$rc" ] && [ "$rc" != 0 ]; then failed=1; mark=" FAILED(rc=$rc)"; fi
  if [ -n "$ts" ] && [ $((now - ts)) -gt "$lim" ]; then stale=1; mark="$mark overdue"; fi
  tip="$tip$tag: $(age "$ts") ago$mark\n"
done
lp=$(rd last-push.ts)
tip="${tip}pushed to R2: $(age "$lp") ago\n"
[ -n "$lp" ] && [ $((now - lp)) -gt 7200 ] && stale=1
# R2 size from bak's cache: <state>/remote-size "ts bytes objects list|restic", <state>/cf-size "sample_epoch bytes objects fetched"
gb() { awk -v b="$1" 'BEGIN { printf "%.2f GB", b / 1e9 }'; }
read -r rt rb _ rsrc <"$S/remote-size" 2>/dev/null || true
case ${rt:-x}${rb:-x} in *[!0-9]*) ;; *)
  r2="R2: $(gb "$rb")"; [ "${rsrc:-}" = list ] && r2="$r2 live"; r2="$r2 ($(age "$rt"))"
  read -r ct cb _ _ <"$S/cf-size" 2>/dev/null || true
  case ${ct:-x}${cb:-x} in *[!0-9]*) ;; *) r2="$r2 · dashboard $(gb "$cb") sampled $(date -d "@$ct" +%H:%M)" ;; esac
  tip="${tip}${r2}\n" ;;
esac
if [ -n "$active" ]; then class=syncing; icon="󰓦"; tip="${tip}running: $active\n"
elif [ "$failed" = 1 ]; then class=failed; icon="󰀦"
elif [ "$stale" = 1 ]; then class=stale; icon="󰓧"
fi
tip="${tip}Left: sync now   Right: bak status"
printf '{"text":"%s","tooltip":"%s","class":"%s"}\n' "$icon" "$tip" "$class"

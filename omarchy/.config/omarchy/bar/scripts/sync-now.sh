#!/bin/bash
# Omarchy bar click: run every bak set now (local snapshots), then push to R2. Detached from the bar.
# One sync at a time: a click while a sync-now job is still running only says so (repeated clicks used to
# start parallel wrappers that all waited on the same backup units and each sent a notification).
if systemctl --user list-units --plain --no-legend --state=active,activating 'bak-sync-now-*.service' 2>/dev/null | grep -q .; then
  notify-send -a bak "Sync already running" "Hover the bak icon to see what's running." 2>/dev/null || true
  exit 0
fi
exec systemd-run --user --collect --quiet --unit="bak-sync-now-$(date +%s)" bash -c '
  systemctl --user start bak-learnings.service bak-tabs.service bak-history.service bak-browsers.service bak-works.service bak-media.service
  systemctl --user start bak-push.service
  notify-send -a bak "Sync finished" "$(~/.local/bin/bak status 2>&1 | grep -E "last successful push" | head -1)" 2>/dev/null || true'

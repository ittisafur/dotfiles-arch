#!/bin/bash
# Omarchy bar click: run every bak set now (local snapshots), then push to R2. Detached from the bar.
exec systemd-run --user --collect --quiet --unit="bak-sync-now-$(date +%s)" bash -c '
  systemctl --user start bak-learnings.service bak-tabs.service bak-history.service bak-browsers.service bak-works.service bak-media.service
  systemctl --user start bak-push.service
  notify-send -a bak "Sync finished" "$(~/.local/bin/bak status 2>&1 | grep -E "last successful push" | head -1)" 2>/dev/null || true'

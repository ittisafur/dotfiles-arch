#!/bin/bash
# Waybar WARP status module
status=$(warp-cli --accept-tos status 2>/dev/null)

if echo "$status" | grep -q "Connected"; then
  loc=$(curl -s --max-time 2 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | grep "loc=" | cut -d= -f2)
  echo '{"text": "󰒄", "tooltip": "WARP: Connected ('"${loc:-...}"')", "class": "connected"}'
elif echo "$status" | grep -q "Connecting"; then
  echo '{"text": "󰒄", "tooltip": "WARP: Connecting...", "class": "connecting"}'
else
  echo '{"text": "󰒃", "tooltip": "WARP: Disconnected", "class": "disconnected"}'
fi

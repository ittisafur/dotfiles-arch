#!/bin/bash
# Omarchy bar: Cloudflare WARP status (same idea as the old Waybar module).
set -eu
status=$(warp-cli --accept-tos status 2>/dev/null || true)

if echo "$status" | grep -q Connected; then
  loc=$(curl -s --max-time 2 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null | grep '^loc=' | cut -d= -f2 || true)
  printf '{"text":"󰒄","tooltip":"WARP: Connected (%s)\\nLeft: disconnect\\nRight: dashboard","class":"active"}\n' "${loc:-...}"
elif echo "$status" | grep -q Connecting; then
  printf '{"text":"󰒄","tooltip":"WARP: Connecting...","class":"connecting"}\n'
else
  printf '{"text":"󰒃","tooltip":"WARP: Disconnected\\nLeft: connect\\nRight: dashboard"}\n'
fi

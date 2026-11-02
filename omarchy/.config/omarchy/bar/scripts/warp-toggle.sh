#!/bin/bash
set -eu
# --accept-tos needed for non-interactive / bar clicks after fresh install
if warp-cli --accept-tos status 2>/dev/null | grep -q Connected; then
  warp-cli --accept-tos disconnect
else
  warp-cli --accept-tos connect
fi

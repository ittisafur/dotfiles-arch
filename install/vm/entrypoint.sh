#!/bin/bash
# Copies the read-only mounted working tree to ~/dotfiles, seeds dummy secrets, runs installer + tests.
set -u
OUT=${OUT:-/out}
mkdir -p "$OUT" "$HOME/.tokens" "$HOME/.config"
cp -a /src "$HOME/dotfiles"
printf 'dummy-github-token\n' >"$HOME/.tokens/.github"; chmod 700 "$HOME/.tokens"; chmod 600 "$HOME/.tokens/.github"
export SHIM_LOG="$OUT/omarchy-shim.log"; : >"$SHIM_LOG"
cd "$HOME/dotfiles"
if [ "${1:-run}" = shell ]; then exec bash; fi
# TIER=all: everything in the foreground (no systemd user manager in the container anyway).
TIER=all FORCE=1 SKIP="${SKIP:-}" sh install/main.sh >"$OUT/main.out" 2>&1; echo $? >"$OUT/main.rc"
T1=$(sed -n 's/.*time: tier 1 total \([0-9]*\)s.*/\1/p' "$OUT/main.out" | tail -n 1)
echo "tier-1 seconds: ${T1:-unknown} (target <= ${TIER1_MAX_SECONDS:-600})" | tee "$OUT/tier1.seconds"
if [ -n "$T1" ] && [ "$T1" -gt "${TIER1_MAX_SECONDS:-600}" ]; then echo "warn: tier 1 took ${T1}s, over the ${TIER1_MAX_SECONDS:-600}s target" >&2; fi
TEST_TIER=all sh install/test.sh >"$OUT/test.out" 2>&1; echo $? >"$OUT/test.rc"
cp -f "$HOME"/.local/state/dotfiles/bootstrap-*.log "$OUT/" 2>/dev/null
echo "main rc=$(cat "$OUT/main.rc") test rc=$(cat "$OUT/test.rc")"

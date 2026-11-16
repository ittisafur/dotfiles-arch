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
FORCE=1 SKIP="${SKIP:-}" sh install/main.sh >"$OUT/main.out" 2>&1; echo $? >"$OUT/main.rc"
sh install/test.sh >"$OUT/test.out" 2>&1; echo $? >"$OUT/test.rc"
cp -f "$HOME"/.local/state/dotfiles/bootstrap-*.log "$OUT/" 2>/dev/null
echo "main rc=$(cat "$OUT/main.rc") test rc=$(cat "$OUT/test.rc")"

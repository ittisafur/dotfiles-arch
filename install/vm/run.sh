#!/bin/sh
# Tier 1: build image, run installer + tests against the CURRENT working tree (read-only mount).
# Usage: install/vm/run.sh [outdir]   env: SKIP="mod mod" to skip modules
set -eu
HERE=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
ROOT=$(CDPATH= cd -P -- "$HERE/../.." && pwd)
OUT=${1:-${TMPDIR:-/tmp}/dotfiles-vm-out}
rm -rf "$OUT"; mkdir -p "$OUT"; chmod 777 "$OUT"
docker build -q -t dotfiles-vm-t1 "$HERE" >/dev/null
docker run --rm -e SKIP="${SKIP:-}" -v "$ROOT:/src:ro" -v "$OUT:/out" dotfiles-vm-t1 run
echo "results in $OUT (main.out test.out omarchy-shim.log)"

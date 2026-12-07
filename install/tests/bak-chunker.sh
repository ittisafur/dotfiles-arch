#!/bin/sh
# Regression: bak aligns a new local repo's chunker polynomial with an existing remote, and `bak push`
# refuses to run when they differ (a restic copy would re-upload everything). Filesystem repos only; no network.
# Usage: ./install/tests/bak-chunker.sh   (skips cleanly without restic)
set -eu
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}
BAK=$ROOT/bin/.local/bin/bak
fail=0
ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*" >&2; fail=1; }
command -v restic >/dev/null 2>&1 || { printf 'skip- restic not installed\n'; exit 0; }

T=$(mktemp -d "${TMPDIR:-/tmp}/bak-chunker.XXXXXX"); trap 'rm -rf "$T"' EXIT INT TERM
export HOME=$T/home XDG_STATE_HOME=$T/state BAK_TOKENS_DIR=$T/tokens BAK_ENV_FILE=/dev/null
export RESTIC_PASSWORD=test-pw RESTIC_CACHE_DIR=$T/cache
export BAK_BROWSE=0 BAK_HISTORY_BROWSE=0   # a test push must never reach the real boot-agent / boot-history-push
# The test pushes between throw-away filesystem repos only; inside a VM the push guard would refuse before the chunker guard runs.
export BACKUP_PUSH_IN_VM=1
mkdir -p "$HOME" "$XDG_STATE_HOME" "$BAK_TOKENS_DIR"
poly() { RESTIC_REPOSITORY=$1 restic cat config 2>/dev/null | sed -n 's/.*"chunker_polynomial": *"\([^"]*\)".*/\1/p'; }
# restic's own size accounting: bytes of data actually stored in the repo
size() { du -sk "$1" | cut -f1; }

mkdir -p "$T/data"; head -c 3000000 /dev/urandom >"$T/data/blob"

# (a) new PC: remote exists (plain init), local created by `bak init` -> polynomials equal, copy dedups
export BAK_REPOSITORY=$T/remote BAK_LOCAL_REPO=$T/a-local BAK_STATE_DIR=$T/a-state
RESTIC_REPOSITORY=$BAK_REPOSITORY restic init >/dev/null 2>&1
RESTIC_REPOSITORY=$BAK_REPOSITORY restic backup "$T/data" >/dev/null 2>&1   # remote already holds the data
"$BAK" init >/dev/null 2>&1 || bad "bak init failed"
pr=$(poly "$T/remote"); pl=$(poly "$T/a-local")
if [ -n "$pr" ] && [ "$pr" = "$pl" ]; then ok "new local repo copies remote polynomial ($pl)"; else bad "polynomial differs after bak init (local $pl remote $pr)"; fi
RESTIC_REPOSITORY=$T/a-local restic backup "$T/data" >/dev/null 2>&1
before=$(size "$T/remote")
id=$(RESTIC_REPOSITORY=$T/a-local restic snapshots --json 2>/dev/null | sed -n 's/.*"short_id": *"\([^"]*\)".*/\1/p' | tail -n1)
RESTIC_REPOSITORY=$T/remote RESTIC_FROM_REPOSITORY=$T/a-local RESTIC_FROM_PASSWORD=$RESTIC_PASSWORD restic copy "$id" >/dev/null 2>&1
grow=$(( $(size "$T/remote") - before ))
if [ "$grow" -lt 500 ]; then ok "aligned copy uploads ~nothing new (+${grow}K)"; else bad "aligned copy grew the remote by ${grow}K"; fi
rm -rf "$T/a-state"; BAK_STATE_DIR=$T/a-state "$BAK" push >"$T/a-push.out" 2>&1 || true
! grep -q REFUSED "$T/a-push.out" && ok "push guard silent when polynomials match" || bad "guard refused matching repos"

# (b) mismatched: plain local init; push must refuse
export BAK_LOCAL_REPO=$T/b-local BAK_STATE_DIR=$T/b-state
RESTIC_REPOSITORY=$T/b-local restic init >/dev/null 2>&1
[ "$(poly "$T/b-local")" != "$pr" ] && ok "plain init gives a different polynomial ($(poly "$T/b-local"))" || bad "unexpected equal polynomials"
if "$BAK" push >"$T/b-push.out" 2>&1; then bad "push succeeded despite mismatch"; else grep -q REFUSED "$T/b-push.out" && ok "push refuses on mismatch" || bad "push failed without REFUSED message"; fi

# (c) override
BAK_PUSH_ALLOW_REUPLOAD=1 "$BAK" push >"$T/c-push.out" 2>&1 || true
if grep -q 'BAK_PUSH_ALLOW_REUPLOAD=1 set' "$T/c-push.out" && ! grep -q REFUSED "$T/c-push.out"; then ok "override lets push continue"; else bad "override not honoured"; fi

# (d) offline/absent remote: bak init falls back to plain init with a warning
export BAK_REPOSITORY=$T/none BAK_LOCAL_REPO=$T/d-local BAK_STATE_DIR=$T/d-state
"$BAK" init >"$T/d.out" 2>&1 || bad "bak init failed with no remote repo"
[ -e "$T/d-local/config" ] && grep -qi 'random chunker' "$T/d.out" && ok "missing remote: plain init with warning" || bad "fallback init wrong"

[ "$fail" -eq 0 ] || exit 1

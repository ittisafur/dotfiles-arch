#!/bin/sh
# Regression: Omarchy bar sync-status.sh — first-backup grace, VM push ignore, real failures still surface.
# Fake BAK_STATE_DIR only; stubs systemctl / systemd-detect-virt. No real bak state, R2, or docker.
# Usage: ./install/tests/syncstatus.sh
set -eu
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}
SS=$ROOT/omarchy/.config/omarchy/bar/scripts/sync-status.sh
fail=0
ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*" >&2; fail=1; }

T=$(mktemp -d "${TMPDIR:-/tmp}/syncstatus.XXXXXX"); trap 'rm -rf "$T"' EXIT INT TERM
mkdir -p "$T/stub" "$T/home"
export HOME=$T/home XDG_STATE_HOME=$T/xdg
# Quiet systemctl (no real bak units); virt stub overridden per case via SYNC_STATUS_ASSUME_VM.
printf '#!/bin/sh\nexit 0\n' >"$T/stub/systemctl"
printf '#!/bin/sh\nexit 1\n' >"$T/stub/systemd-detect-virt"
chmod +x "$T/stub/systemctl" "$T/stub/systemd-detect-virt"
export PATH="$T/stub:$PATH"

# ---- syntax: shell wrapper + embedded python ---------------------------------
if sh -n "$SS" 2>"$T/sh.err"; then ok "sh -n sync-status.sh"
else bad "sh -n: $(head -n 1 "$T/sh.err")"; fi
# Body between <<'PY' and the closing PY marker (exclusive).
awk 'BEGIN{p=0} /<<'\''PY'\''/{p=1; next} /^PY$/{exit} p' "$SS" >"$T/body.py"
if [ -s "$T/body.py" ] && python3 -I -m py_compile "$T/body.py" 2>"$T/py.err"; then
  ok "python3 -I py_compile sync-status body"
else
  bad "py_compile: $(head -n 1 "$T/py.err" 2>/dev/null || echo empty body)"
fi

run() { # $1=state_dir  then KEY=VAL overrides...
  st=$1; shift
  export BAK_STATE_DIR=$st
  env "$@" "$SS" >"$T/out.json" 2>"$T/out.err" || {
    bad "sync-status exited non-zero: $(head -n 2 "$T/out.err")"
    return 1
  }
}

cls() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["class"])' "$T/out.json"; }
tip() { python3 -I -c 'import json,sys; print(json.load(open(sys.argv[1]))["tooltip"])' "$T/out.json"; }

fresh_state() { # $1 = state dir; creates empty restic-ish local/config
  st=$1
  rm -rf "$st"
  mkdir -p "$st/local"
  printf 'fake-restic-config\n' >"$st/local/config"
}

stamp_all_ok() { # $1=state $2=age_sec_ago for every set; $3=optional push age_sec_ago
  st=$1; age=${2:-60}; now=$(date +%s); ts=$((now - age))
  for t in learnings tabs history browsers works media; do
    printf '%s\n' "$ts" >"$st/last-$t.ts"
    printf '0\n' >"$st/last-$t.rc"
  done
  if [ -n "${3-}" ]; then printf '%s\n' "$((now - $3))" >"$st/last-push.ts"; fi
}

# ---- 1. fresh repo + no snapshots (in VM) => ok + "first backup pending" ------
fresh_state "$T/s1"
run "$T/s1" SYNC_STATUS_ASSUME_VM=1 SYNC_STATUS_FIRST_GRACE_HOURS=36
c=$(cls); t=$(tip)
if [ "$c" = ok ] && printf '%s\n' "$t" | grep -q 'first backup pending'; then
  ok "fresh repo, no snapshots => class ok + first backup pending"
else
  bad "fresh repo expected ok/pending (class=$c tip=$(printf '%s' "$t" | tr '\n' '|' | cut -c1-120))"
fi
printf '%s\n' "$t" | grep -q 'push: disabled in VMs' && ok "fresh VM tip mentions push disabled" \
  || bad "fresh VM tip missing push: disabled in VMs"

# ---- 2. old repo + no snapshot => stale/overdue --------------------------------
fresh_state "$T/s2"
old=$(( $(date +%s) - 7200 ))
touch -d "@$old" "$T/s2/local/config" 2>/dev/null || touch -t "$(date -d "@$old" +%Y%m%d%H%M.%S)" "$T/s2/local/config"
run "$T/s2" SYNC_STATUS_ASSUME_VM=1 SYNC_STATUS_FIRST_GRACE_HOURS=1
c=$(cls); t=$(tip)
if [ "$c" = stale ] && printf '%s\n' "$t" | grep -q overdue; then
  ok "old repo, no snapshot => stale/overdue"
else
  bad "old repo expected stale/overdue (class=$c)"
fi

# ---- 3. snapshot older than threshold => overdue -------------------------------
fresh_state "$T/s3"
stamp_all_ok "$T/s3" 60
printf '%s\n' "$(( $(date +%s) - 14400 ))" >"$T/s3/last-learnings.ts"
printf '0\n' >"$T/s3/last-learnings.rc"
run "$T/s3" SYNC_STATUS_ASSUME_VM=1
c=$(cls); t=$(tip)
if [ "$c" = stale ] && printf '%s\n' "$t" | grep -E 'learnings.*overdue' >/dev/null; then
  ok "snapshot older than threshold => overdue"
else
  bad "old snapshot expected stale/overdue (class=$c)"
fi

# ---- 4. failed last run => failed ----------------------------------------------
fresh_state "$T/s4"
stamp_all_ok "$T/s4" 60 60
printf '1\n' >"$T/s4/last-works.rc"
run "$T/s4" SYNC_STATUS_ASSUME_VM=0
c=$(cls); t=$(tip)
if [ "$c" = failed ] && printf '%s\n' "$t" | grep -q 'failed (rc 1)'; then
  ok "failed last run => failed"
else
  bad "failed run expected class failed (class=$c)"
fi

# ---- 5. in-VM stale push => not stale ------------------------------------------
fresh_state "$T/s5"
stamp_all_ok "$T/s5" 60
run "$T/s5" SYNC_STATUS_ASSUME_VM=1
c=$(cls); t=$(tip)
if [ "$c" = ok ] && printf '%s\n' "$t" | grep -q 'push: disabled in VMs'; then
  ok "in-VM missing push => not stale"
else
  bad "in-VM stale push expected ok (class=$c)"
fi
printf '%s\n' "$(( $(date +%s) - 86400 ))" >"$T/s5/last-push.ts"
run "$T/s5" SYNC_STATUS_ASSUME_VM=1
c=$(cls)
[ "$c" = ok ] && ok "in-VM old push stamp => still ok" || bad "in-VM old push raised class=$c"

# ---- 6. outside VM stale push => stale -----------------------------------------
fresh_state "$T/s6"
stamp_all_ok "$T/s6" 60
run "$T/s6" SYNC_STATUS_ASSUME_VM=0
c=$(cls)
[ "$c" = stale ] && ok "outside VM missing push => stale" || bad "outside VM missing push class=$c"
printf '%s\n' "$(( $(date +%s) - 10800 ))" >"$T/s6/last-push.ts"
run "$T/s6" SYNC_STATUS_ASSUME_VM=0
c=$(cls)
[ "$c" = stale ] && ok "outside VM old push => stale" || bad "outside VM old push class=$c"

# ---- 7. set with snapshot keeps thresholds even during grace -------------------
fresh_state "$T/s7"
stamp_all_ok "$T/s7" 60 60
printf '%s\n' "$(( $(date +%s) - 14400 ))" >"$T/s7/last-learnings.ts"
run "$T/s7" SYNC_STATUS_ASSUME_VM=1 SYNC_STATUS_FIRST_GRACE_HOURS=36
c=$(cls)
[ "$c" = stale ] && ok "grace does not hide an overdue snapshot" || bad "grace hid overdue snapshot (class=$c)"

[ "$fail" -eq 0 ] || exit 1

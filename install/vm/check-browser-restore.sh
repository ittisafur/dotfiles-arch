#!/usr/bin/env bash
# Machine-readable browsers/tabs/keyring restore checklist for a golden VM (or any host).
# Exit 0 only when all hard checks pass. Keyring login-password semantics are WARN-only.
#
#   sh install/vm/check-browser-restore.sh [outdir]
#
# Prints KEY=value lines and a final RESULT=pass|fail. Does not read profile contents beyond existence.

set -u
OUT=${1:-}
HOME_DIR=${HOME:-}
fail=0
warn=0

emit() { printf '%s\n' "$1"; [ -n "$OUT" ] && printf '%s\n' "$1" >>"$OUT/browser-restore-report.txt"; }

if [ -n "$OUT" ]; then
  mkdir -p "$OUT"
  : >"$OUT/browser-restore-report.txt"
fi

emit "host=$(hostname 2>/dev/null || echo unknown)"
emit "user=${USER:-unknown}"
emit "home=$HOME_DIR"
emit "checked_at=$(date -u +%FT%TZ)"

check_dir() { # label path
  local label=$1 path=$2
  if [ -d "$path" ]; then
    emit "CHECK_${label}=PASS path=$path"
  else
    emit "CHECK_${label}=FAIL path=$path"
    fail=$((fail + 1))
  fi
}

check_any_dir() { # label path...
  local label=$1; shift
  local p
  for p in "$@"; do
    if [ -d "$p" ]; then
      emit "CHECK_${label}=PASS path=$p"
      return 0
    fi
  done
  emit "CHECK_${label}=FAIL none of: $*"
  fail=$((fail + 1))
}

# At least one Chromium-family or Firefox profile tree
check_any_dir BROWSER_PROFILE \
  "$HOME_DIR/.config/google-chrome" \
  "$HOME_DIR/.config/chromium" \
  "$HOME_DIR/.config/BraveSoftware" \
  "$HOME_DIR/.config/vivaldi" \
  "$HOME_DIR/.config/microsoft-edge" \
  "$HOME_DIR/.mozilla" \
  "$HOME_DIR/.config/mozilla"

# Keyring files (login key decrypts browser secrets when the login password matches)
if [ -d "$HOME_DIR/.local/share/keyrings" ] && \
  find "$HOME_DIR/.local/share/keyrings" -maxdepth 1 \( -name '*.keyring' -o -name '*.keystore' \) 2>/dev/null | grep -q .; then
  emit "CHECK_KEYRING=PASS path=$HOME_DIR/.local/share/keyrings"
else
  emit "CHECK_KEYRING=FAIL path=$HOME_DIR/.local/share/keyrings"
  fail=$((fail + 1))
fi

# Tabs / sessions: either live profile Sessions or bak tabs-stage overlay
tabs_ok=0
if find "$HOME_DIR/.config" "$HOME_DIR/.mozilla" "$HOME_DIR/.config/mozilla" -maxdepth 5 -type d \
  \( -name Sessions -o -name sessionstore-backups \) 2>/dev/null | grep -q .; then
  tabs_ok=1
fi
if [ -d "${XDG_STATE_HOME:-$HOME_DIR/.local/state}/bak/tabs-stage" ] && \
  find "${XDG_STATE_HOME:-$HOME_DIR/.local/state}/bak/tabs-stage" -type f 2>/dev/null | grep -q .; then
  tabs_ok=1
fi
if [ "$tabs_ok" -eq 1 ]; then
  emit "CHECK_TABS=PASS"
else
  emit "CHECK_TABS=FAIL no Sessions/sessionstore-backups or tabs-stage"
  fail=$((fail + 1))
fi

# Soft: adopt markers prove bak moved a fresh profile aside
if find "$HOME_DIR" -maxdepth 5 -type d -name '*.pre-adopt.*' 2>/dev/null | head -n 1 | grep -q .; then
  emit "CHECK_ADOPT_MARKERS=PASS"
else
  emit "CHECK_ADOPT_MARKERS=WARN none found (ok if restore landed on empty paths)"
  warn=$((warn + 1))
fi

emit "EXCEPTION_KEYRING=passwords decrypt only with matching login password or after unlocking the restored login keyring once; log out/in after restore"
emit "warn_count=$warn"
emit "fail_count=$fail"
if [ "$fail" -eq 0 ]; then
  emit "RESULT=pass"
  exit 0
fi
emit "RESULT=fail"
exit 1

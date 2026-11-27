#!/bin/sh
# Runs ON the machine under test (feed it over ssh: `ssh guest sh -s <guest-status.sh`): prints one key=value per line
# describing whether the installer's tier 2 and the background `bak adopt` restores have finished.
#
#   tier2=done|failed|running|starting|stuck|none    (none: no tier2.status newer than MIN_EPOCH)
#   tier2_failed=<modules>          tier2_reason=<why stuck>
#   adopt=none|pending|stuck|finished      adopt_pending=<tags> adopt_stuck=<tags> adopt_failed=<tags>
#   final=1 when tier 2 is done|failed AND no adopt is pending (stuck ones count as final, they will not move on their own)
#
# Env: MIN_EPOCH=0 ignore a tier2.status older than this unix time (stale file from an earlier run);
#      STUCK_SECS=1800 a starting|running status whose status AND log files have not been touched for this long is "stuck";
#      BAK_STATE_DIR / XDG_STATE_HOME as bak/main.sh use them.
set -u
MIN_EPOCH=${MIN_EPOCH:-0}; STUCK_SECS=${STUCK_SECS:-1800}
DOT=${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles
BAKD=${BAK_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/bak}
now=$(date +%s)
mt() { stat -c %Y "$1" 2>/dev/null || echo 0; }
newest() { # newest mtime of the given files
  _n=0; for _f in "$@"; do [ -e "$_f" ] || continue; _m=$(mt "$_f"); [ "$_m" -gt "$_n" ] && _n=$_m; done; echo "$_n"
}
val() { sed -n "s/^$2=//p" "$1" | head -n 1; }

t2=none; t2f=''; t2r=''
f=$DOT/tier2.status
if [ -r "$f" ] && [ "$(mt "$f")" -ge "$MIN_EPOCH" ]; then
  t2=$(val "$f" state); t2f=$(val "$f" failed); [ -n "$t2" ] || t2=none
  case $t2 in
    starting|running)
      u=$(val "$f" unit); l=$(val "$f" log); age=$((now - $(newest "$f" "$l")))
      if [ "$age" -gt "$STUCK_SECS" ]; then t2=stuck; t2r="no log activity for ${age}s"
      elif [ -n "$u" ] && [ "$u" != foreground ] && command -v systemctl >/dev/null 2>&1 && systemctl --user show-environment >/dev/null 2>&1 \
           && ! systemctl --user is-active --quiet "$u" 2>/dev/null; then
        # the unit is gone but the status never reached done|failed: it died; give the status write a moment first
        sleep 5; [ "$(val "$f" state)" = done ] || [ "$(val "$f" state)" = failed ] || { t2=stuck; t2r="unit $u is not active"; }
        case $t2 in stuck) ;; *) t2=$(val "$f" state); t2f=$(val "$f" failed) ;; esac
      fi ;;
  esac
fi

pend=''; stuck=''; failed=''; n=0
for s in "$BAKD"/adopt-*.status; do
  [ -r "$s" ] || continue
  n=$((n + 1)); tag=${s##*/adopt-}; tag=${tag%.status}
  st=$(val "$s" state); pid=$(val "$s" pid); l=$(val "$s" log); [ -n "$l" ] || l=$BAKD/adopt-$tag.log
  case $st in
    starting|running)
      age=$((now - $(newest "$s" "$l")))
      if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then stuck="$stuck $tag"      # interrupted: nothing will finish it
      elif [ "$age" -gt "$STUCK_SECS" ]; then stuck="$stuck $tag"
      else pend="$pend $tag"; fi ;;
    failed) failed="$failed $tag" ;;
  esac
done
a=none; [ "$n" -gt 0 ] && a=finished; [ -n "$stuck" ] && a=stuck; [ -n "$pend" ] && a=pending
fin=0
case $t2 in done|failed|stuck) [ -z "$pend" ] && fin=1 ;; esac
printf 'tier2=%s\ntier2_failed=%s\ntier2_reason=%s\nadopt=%s\nadopt_pending=%s\nadopt_stuck=%s\nadopt_failed=%s\nfinal=%s\n' \
  "$t2" "$t2f" "$t2r" "$a" "${pend# }" "${stuck# }" "${failed# }" "$fin"

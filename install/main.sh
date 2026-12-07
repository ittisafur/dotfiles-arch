#!/bin/sh
# Omarchy fresh-install bootstrap for ~/dotfiles (dotfiles-arch).
# Usage:
#   FORCE=1 ./install/main.sh                     # tier 1 now, tier 2 in the background (default)
#   TIER=all FORCE=1 ./install/main.sh            # everything in the foreground (golden-VM test)
#   TIER=1 ./install/main.sh                      # tier 1 only ; TIER=2 ./install/main.sh  tier 2 only (foreground)
#   SKIP="apps bengali" ./install/main.sh         # never run these modules
#   ONLY="repos project-deps" ./install/main.sh   # run only these modules (tier rules still apply)
#   ./install/main.sh --list                      # print the tier 1 / tier 2 order (with SKIP/ONLY applied), run nothing
#   HERMES_DEFAULT=1 FORCE=1 ./install/main.sh    # set Omarchy default agent to hermes (else cursor-agent)
#
# Tier 1 (foreground, "work-ready"): what you need to clone, build, test and push office repos.
# Tier 2 (detached `systemd-run --user --unit=dotfiles-tier2-<ts>`): everything else, logged to
#   ~/.local/state/dotfiles/tier2-<ts>.log, status in ~/.local/state/dotfiles/tier2.status, notify-send when
#   done (with the manual re-login checklist). Needs passwordless sudo for the run (FORCE=1 or SUDO_NOPASSWD=1);
#   without it, or without a systemd user manager, tier 2 runs in the foreground right after tier 1.
# Every module logs `time: <module> start/end <seconds>s` so tier timings can be read from the log.
#
# Dedicated agent modules (same pattern as hindsight):
#   84-cursor-agent.sh     Linux clipboard image-paste patch for cursor-agent TUI
#   85-hindsight.sh        Hindsight agent memory (capture hook + MCP)
#   86-hermes.sh           Hermes Agent full setup + config
#   87-claude-plugins.sh   Claude Code workflow / LSP plugins
#   88-claude-skills.sh    Anthropic document + example skill packs
#   89-agent-skills.sh     cross-link Omarchy/Cursor skills into every agent

set -eu

# Tier 1: in this order. The restores (learnings first, then works) run before `repos`, so `repos` only
# clones what the works snapshot did not bring back (it skips dirs that already have .git); third-party
# clones are deferred to `adopt-git` in tier 2. Work repos before the toolchain so a slow mirror never
# blocks the clone.
TIER1_MODULES="deps dirs dotfiles tokens bash git backup restore-work repos mise-core docker postgres mysql"
# Tier 2: everything else (AUR apps, desktop polish, agents, full mise, nvim, big restores, per-project deps).
TIER2_MODULES="hypr bar apps trackers tailscale remote-wsl passwords devtools jupyter nvim gcloud bengali cursor-agent hermes claude-plugins claude-skills agent-skills hindsight adopt-git repos-extra restore-rest project-deps first-backup virt boot-agent"
# Critical modules abort the run when they fail.
CRITICAL="deps dirs dotfiles"
# Things no installer can do for you; printed at the end of tier 1 and in the tier-2 notification.
MANUAL_LOGINS="gcloud auth login (once per account: see install/README.md) | aws sso login | vercel login | railway login | firebase login | docker login | sudo tailscale up | bw login | log out/in once (docker group; safe for tier 2 while linger is on: loginctl enable-linger ${USER:-$(id -un)})"
# Environment handed to the tier-2 unit (systemd-run does not inherit the caller's environment).
TIER2_ENV="FORCE SKIP ONLY BAK_ADOPT_GIT_DEFER RESTORE_WORKS_BACKGROUND SUDO_NOPASSWD HERMES_DEFAULT BACKUP_NO_SYSTEMD BACKUP_PUSH_IN_VM FIRST_BACKUP_IN_VM FIRST_BACKUP_TIMEOUT FIRST_BACKUP_TAGS BAK_STATE_DIR FORCE_DB_RESET REPOS_FILE REPOS_CLASSES TAILSCALE_AUTHKEY BOOT_REPO BOOT_AGENT_PREFIX BOOT_AGENT_NO_PKG BOOT_AGENT_PREBUILT BOOT_INSTALL_BAK_RS BAK_RS_PREFIX BAK_PREBUILT BAK_RELEASE_VERSION BAK_RELEASE_SHA256_BAK BAK_RELEASE_SHA256_AGENT PROJECT_DEPS_ROOTS PROJECT_DEPS_TIMEOUT PROJECT_DEPS_DEPTH PROJECT_DEPS_ALL REMOTE_WSL_HOST REMOTE_WSL_USER WAYLAND_DISPLAY DISPLAY HYPRLAND_INSTANCE_SIGNATURE XDG_RUNTIME_DIR DBUS_SESSION_BUS_ADDRESS XDG_CURRENT_DESKTOP LANG"

TIER=${TIER:-auto}
case "$TIER" in auto|all|1|2) ;; *) echo "error: TIER must be auto, all, 1 or 2 (got: $TIER)" >&2; exit 2 ;; esac
LIST_ONLY=
[ "${1:-}" = "--list" ] && LIST_ONLY=1

LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
TIER2_STATUS="$LOG_DIR/tier2.status"

# Tee everything to a log file; preserve the real exit code.
if [ -z "${BOOTSTRAP_LOGGING:-}" ] && [ -z "$LIST_ONLY" ]; then
  mkdir -p "$LOG_DIR"
  BOOTSTRAP_LOG="$LOG_DIR/bootstrap-$(date +%Y%m%d-%H%M%S).log"
  _rcf=$(mktemp)
  # `&& ... || ...` keeps set -e from killing the group before the code is recorded.
  { BOOTSTRAP_LOGGING=1 BOOTSTRAP_LOG="$BOOTSTRAP_LOG" sh "$0" "$@" && echo 0 >"$_rcf" || echo $? >"$_rcf"; } 2>&1 | tee "$BOOTSTRAP_LOG"
  _rc=$(cat "$_rcf"); rm -f "$_rcf"
  printf 'log: %s\n' "$BOOTSTRAP_LOG"
  exit "$_rc"
fi

INSTALL_DIR=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
DOTFILES_ROOT=$(CDPATH= cd -P -- "$INSTALL_DIR/.." && pwd)
export DOTFILES_ROOT INSTALL_DIR

# shellcheck disable=SC1091
. "$INSTALL_DIR/lib.sh"
. "$INSTALL_DIR/bak-prebuilt.sh"
. "$INSTALL_DIR/10-deps.sh"
. "$INSTALL_DIR/15-dirs.sh"
. "$INSTALL_DIR/20-dotfiles.sh"
. "$INSTALL_DIR/25-git.sh"
. "$INSTALL_DIR/30-hypr.sh"
. "$INSTALL_DIR/40-bar.sh"
. "$INSTALL_DIR/50-tokens.sh"
. "$INSTALL_DIR/55-workdev.sh"
. "$INSTALL_DIR/60-apps.sh"
. "$INSTALL_DIR/61-trackers.sh"
. "$INSTALL_DIR/63-tailscale.sh"
. "$INSTALL_DIR/64-remote-wsl.sh"
. "$INSTALL_DIR/62-passwords.sh"
. "$INSTALL_DIR/65-devtools.sh"
. "$INSTALL_DIR/66-jupyter.sh"
. "$INSTALL_DIR/68-nvim.sh"
. "$INSTALL_DIR/67-gcloud.sh"
. "$INSTALL_DIR/70-bash.sh"
. "$INSTALL_DIR/80-bengali.sh"
. "$INSTALL_DIR/84-cursor-agent.sh"
. "$INSTALL_DIR/85-hindsight.sh"
. "$INSTALL_DIR/86-hermes.sh"
. "$INSTALL_DIR/87-claude-plugins.sh"
. "$INSTALL_DIR/88-claude-skills.sh"
. "$INSTALL_DIR/89-agent-skills.sh"
. "$INSTALL_DIR/90-postgres.sh"
. "$INSTALL_DIR/91-mysql.sh"
. "$INSTALL_DIR/92-repos.sh"
. "$INSTALL_DIR/93-backup.sh"
. "$INSTALL_DIR/94-virt.sh"
. "$INSTALL_DIR/95-boot-agent.sh"
. "$INSTALL_DIR/96-restore.sh"
. "$INSTALL_DIR/97-project-deps.sh"

# Which tiers this invocation runs in the foreground, and whether tier 2 is handed to systemd.
case "$TIER" in
  auto) FG_TIERS="1"; BG_TIER2=1 ;;
  all) FG_TIERS="1 2"; BG_TIER2= ;;
  1) FG_TIERS="1"; BG_TIER2= ;;
  2) FG_TIERS="2"; BG_TIER2= ;;
esac

_tier_modules() { if [ "$1" = 1 ]; then printf '%s' "$TIER1_MODULES"; else printf '%s' "$TIER2_MODULES"; fi; }

if [ -n "$LIST_ONLY" ]; then
  for _t in 1 2; do
    _out=""
    for _m in $(_tier_modules "$_t"); do
      if should_skip "$_m"; then _out="$_out ($_m:skip)"; else _out="$_out $_m"; fi
    done
    case " $FG_TIERS " in *" $_t "*) _how="foreground" ;; *) _how="${BG_TIER2:+background (systemd-run --user)}" ;; esac
    printf 'tier %s [%s]:%s\n' "$_t" "${_how:-not run (TIER=$TIER)}" "$_out"
  done
  exit 0
fi

log "DOTFILES_ROOT=$DOTFILES_ROOT"
log "TIER=$TIER SKIP=${SKIP:-<none>} ONLY=${ONLY:-<none>}"

# Make freshly installed user tools visible to every later module (mise shims last: never shadow system tools).
PATH="$HOME/.local/bin:/opt/google-cloud-cli/bin:$PATH:$HOME/.local/share/mise/shims"
export PATH
# The fresh-machine restores live in restore-work / restore-rest; the backup module itself never adopts.
DOTFILES_ADOPT=${DOTFILES_ADOPT:-${BACKUP_ADOPT:-}}
export DOTFILES_ADOPT

trap sudo_session_end EXIT
trap "sudo_session_end; exit 130" INT TERM
sudo_session_begin

OK_LIST=""; FAIL_LIST=""; SKIP_LIST=""; ABORTED=; TIER2_BG_UNIT=; TIER2_BG_LOG=

# run_tier <n>: run that tier's modules in order, one subshell each, with a timing line per module.
run_tier() {
  _tier=$1
  _tt0=$(date +%s)
  log "==== tier $_tier start $(date '+%F %T') ===="
  for _m in $(_tier_modules "$_tier"); do
    if should_skip "$_m"; then
      log "skip: $_m"
      SKIP_LIST="$SKIP_LIST $_m"
      continue
    fi
    log "==> $_m"
    _fn="install_$(printf '%s' "$_m" | tr '-' '_')"
    _t0=$(date +%s)
    log "time: $_m start $(date +%T)"
    # Each module runs in its own subshell: a die/exit fails that module only.
    set +e
    if [ "$_m" = backup ]; then
      ( set -e; BACKUP_ADOPT=0; "$_fn" )
    else
      ( set -e; "$_fn" )
    fi
    _rc=$?
    set -e
    log "time: $_m end $(date +%T) $(( $(date +%s) - _t0 ))s rc=$_rc"
    if [ "$_rc" -eq 0 ]; then
      OK_LIST="$OK_LIST $_m"
    else
      FAIL_LIST="$FAIL_LIST $_m"
      warn "module failed: $_m (exit $_rc)"
      for _c in $CRITICAL; do
        if [ "$_c" = "$_m" ]; then
          warn "critical module failed — aborting"
          ABORTED=1
          break 2
        fi
      done
    fi
  done
  log "time: tier $_tier total $(( $(date +%s) - _tt0 ))s"
  log "==== tier $_tier done $(date '+%F %T') ===="
}

write_tier2_status() { # key=value ...
  mkdir -p "$LOG_DIR"
  _st=$(mktemp "$LOG_DIR/.tier2.XXXXXX")
  printf '%s\n' "$@" >"$_st"
  mv -f "$_st" "$TIER2_STATUS"
}

# enable_linger: tier 2 runs as a systemd --user unit; without linger the user manager (and the unit) is stopped when the last
# login session ends (log out/in, a reboot before it finishes). Own user, no password needed (polkit). Never fatal.
enable_linger() {
  _lu=${USER:-$(id -un)}
  if ! command -v loginctl >/dev/null 2>&1; then
    warn "loginctl not found: cannot enable linger; do not log out until tier 2 is done"
    return 0
  fi
  if [ "$(loginctl show-user "$_lu" -p Linger --value 2>/dev/null || true)" = yes ]; then
    log "linger already enabled for $_lu"
    return 0
  fi
  if loginctl enable-linger "$_lu" 2>/dev/null; then
    log "linger enabled for $_lu: tier 2 survives a log out/in"
  else
    warn "could not enable linger: tier 2 stops if you log out. Run this by hand, then it is safe:  loginctl enable-linger $_lu"
  fi
  return 0
}

# launch_tier2: hand tier 2 to a transient user unit. Returns 1 when it has to run in the foreground.
launch_tier2() {
  if ! command -v systemd-run >/dev/null 2>&1 || ! systemctl --user show-environment >/dev/null 2>&1; then
    warn "no systemd user manager: tier 2 runs in the foreground"
    return 1
  fi
  # `-k` ignores a cached tty timestamp: that would not survive into the unit (no tty, other session).
  if [ -z "${SUDOERS_DROPIN:-}" ] && ! sudo -n -k true 2>/dev/null; then
    warn "no passwordless sudo for a background run (needs FORCE=1 or SUDO_NOPASSWD=1, or a NOPASSWD rule)"
    warn "tier 2 runs in the FOREGROUND now (it takes a while; Ctrl-C stops it, re-run with TIER=2 ./install/main.sh)"
    return 1
  fi
  enable_linger
  _ts=$(date +%Y%m%d-%H%M%S)
  _unit="dotfiles-tier2-$_ts"
  _log2="$LOG_DIR/tier2-$_ts.log"
  : >"$_log2"
  set --
  # Safety net first: if the unit dies before finish_tier2 (killed, crash, set -e), mark tier 2 failed + notify.
  set -- "--property=ExecStopPost=/bin/sh $INSTALL_DIR/tier2-stoppost.sh $TIER2_STATUS $_unit $_log2"
  for _v in $TIER2_ENV; do
    eval "_isset=\${$_v+x}"
    [ -n "$_isset" ] && set -- "$@" "--setenv=$_v"
  done
  if [ -n "${SUDOERS_DROPIN:-}" ]; then
    # Safety net: if the unit is killed before its own cleanup runs, the temporary sudo rule still goes.
    set -- "$@" "--property=ExecStopPost=-/usr/bin/sudo -n /usr/bin/rm -f $SUDOERS_DROPIN"
  fi
  write_tier2_status "state=starting" "unit=$_unit" "log=$_log2" "started=$(date '+%F %T')"
  if ! systemd-run --user --quiet --collect --unit="$_unit" \
      --description="dotfiles install tier 2" \
      --property=Nice=10 \
      --property="StandardOutput=append:$_log2" --property="StandardError=append:$_log2" \
      --setenv=TIER=2 --setenv=BOOTSTRAP_LOGGING=1 --setenv="BOOTSTRAP_LOG=$_log2" \
      --setenv="TIER2_UNIT=$_unit" --setenv="DOTFILES_ADOPT=${DOTFILES_ADOPT:-}" \
      --setenv="PATH=$PATH" --setenv="HOME=$HOME" --setenv="USER=${USER:-$(id -un)}" \
      "$@" /bin/sh "$INSTALL_DIR/main.sh"; then
    warn "systemd-run failed: tier 2 runs in the foreground"
    rm -f "$TIER2_STATUS"
    return 1
  fi
  # Hand the temporary sudo rule over to the tier-2 run (it removes it when it ends, see lib.sh).
  if [ -n "${SUDOERS_DROPIN:-}" ]; then
    [ -n "${SUDO_WATCHDOG_PID:-}" ] && kill "$SUDO_WATCHDOG_PID" 2>/dev/null || true
    SUDO_WATCHDOG_PID=
    SUDOERS_DROPIN=
  fi
  TIER2_BG_UNIT=$_unit
  TIER2_BG_LOG=$_log2
  log "tier 2 started in the background: unit $_unit"
  log "  follow:  tail -f $_log2      (or: journalctl --user -u $_unit)"
  log "  status:  cat $TIER2_STATUS ; systemctl --user status $_unit"
  return 0
}

# finish_tier2: status file, desktop notification, full smoke test (tier-2 run only).
finish_tier2() {
  _state=done
  [ -n "$FAIL_LIST" ] && _state=failed
  # Per-project failures from project-deps (written by 97-project-deps.sh: failed=<list>).
  _pdf=""; _pda=""
  if [ -r "$LOG_DIR/project-deps.status" ]; then
    _pdf=$(sed -n 's/^failed=//p' "$LOG_DIR/project-deps.status")
    _pda=$(sed -n 's/^attention=//p' "$LOG_DIR/project-deps.status")
  fi
  write_tier2_status "state=$_state" "unit=${TIER2_UNIT:-foreground}" "log=${BOOTSTRAP_LOG:-}" \
    "finished=$(date '+%F %T')" "ok=${OK_LIST# }" "failed=${FAIL_LIST# }" "project_deps_failed=$_pdf" "project_deps_attention=$_pda"
  _tests=""
  if [ -n "${TIER2_UNIT:-}" ] && [ -x "$INSTALL_DIR/test.sh" ]; then
    log "==== install/test.sh (full) ===="
    if TEST_TIER=all "$INSTALL_DIR/test.sh"; then _tests="tests passed"; else _tests="tests FAILED (see log)"; fi
  fi
  dismiss_resolved_first_run_notices
  if command -v notify-send >/dev/null 2>&1; then
    if [ "$_state" = done ]; then _title="dotfiles: tier 2 done"; _urg=normal; else _title="dotfiles: tier 2 finished with failures"; _urg=critical; fi
    _body="${FAIL_LIST:+failed:$FAIL_LIST
}${_pdf:+project-deps failed: $_pdf
}${_pda:+project-deps needs attention: $_pda
}${_tests:+$_tests
}Re-login: $MANUAL_LOGINS
log: ${BOOTSTRAP_LOG:-}"
    notify-send -u "$_urg" -a dotfiles "$_title" "$_body" 2>/dev/null || true
  fi
}

case " $FG_TIERS " in *" 1 "*) run_tier 1 ;; esac
if [ -z "$ABORTED" ]; then
  case " $FG_TIERS " in
    *" 2 "*)
      [ "$TIER" = 2 ] && rm -f "$LOG_DIR/project-deps.status"
      [ -n "${TIER2_UNIT:-}" ] && write_tier2_status "state=running" "unit=$TIER2_UNIT" "log=${BOOTSTRAP_LOG:-}" "started=$(date '+%F %T')"
      run_tier 2
      [ "$TIER" = 2 ] && finish_tier2 ;;
    *)
      _t2_any=
      for _m in $TIER2_MODULES; do should_skip "$_m" || { _t2_any=1; break; }; done
      [ -n "$_t2_any" ] || BG_TIER2=
      if [ -n "$BG_TIER2" ] && ! launch_tier2; then
        run_tier 2
      fi ;;
  esac
fi

log ""
log "==== bootstrap summary (TIER=$TIER) ===="
log "ok:     ${OK_LIST:-<none>}"
log "skip:   ${SKIP_LIST:-<none>}"
log "failed: ${FAIL_LIST:-<none>}"
[ -n "${BOOTSTRAP_LOG:-}" ] && log "log:    $BOOTSTRAP_LOG"
log "re-login by hand: $MANUAL_LOGINS"

_t2_line=
[ -n "$TIER2_BG_UNIT" ] && _t2_line="tier 2 running in $TIER2_BG_UNIT, log: $TIER2_BG_LOG"
if [ -n "$FAIL_LIST" ]; then
  log "re-run only the failed ones with: ONLY=\"${FAIL_LIST# }\" TIER=all ./install/main.sh"
  [ -n "$_t2_line" ] && log "tier 1 finished with failures — $_t2_line"
  exit 1
fi
if [ -n "$_t2_line" ]; then
  log "tier 1 complete — $_t2_line"
  log "  status: cat $TIER2_STATUS   (a desktop notification arrives when tier 2 ends)"
elif [ "$TIER" = 1 ]; then
  log "tier 1 complete (tier 2 not run: TIER=1)"
else
  log "bootstrap complete"
fi
log "next: ./install/test.sh ; SUPER+SHIFT+H Hermes ; SUPER+SHIFT+I Bangla"

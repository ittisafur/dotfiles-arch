#!/bin/sh
# Omarchy fresh-install bootstrap for ~/dotfiles (dotfiles-arch).
# Usage:
#   FORCE=1 ./install/main.sh
#   SKIP="apps bengali" ./install/main.sh
#   HERMES_DEFAULT=1 FORCE=1 ./install/main.sh   # set Omarchy default agent to hermes (else cursor-agent)
#
# Dedicated agent modules (same pattern as hindsight):
#   84-cursor-agent.sh     Linux clipboard image-paste patch for cursor-agent TUI
#   85-hindsight.sh        Hindsight agent memory (capture hook + MCP)
#   86-hermes.sh           Hermes Agent full setup + config
#   87-claude-plugins.sh   Claude Code workflow / LSP plugins
#   88-claude-skills.sh    Anthropic document + example skill packs
#   89-agent-skills.sh     cross-link Omarchy/Cursor skills into every agent

set -eu

# Tee everything to a log file; preserve the real exit code.
if [ -z "${BOOTSTRAP_LOGGING:-}" ]; then
  LOG_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles"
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
. "$INSTALL_DIR/10-deps.sh"
. "$INSTALL_DIR/15-dirs.sh"
. "$INSTALL_DIR/20-dotfiles.sh"
. "$INSTALL_DIR/30-hypr.sh"
. "$INSTALL_DIR/40-bar.sh"
. "$INSTALL_DIR/50-tokens.sh"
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

log "DOTFILES_ROOT=$DOTFILES_ROOT"
log "SKIP=${SKIP:-<none>}"

# Make freshly installed user tools visible to every later module.
PATH="$HOME/.local/bin:/opt/google-cloud-cli/bin:$PATH"
export PATH

# Ordered module list. Critical modules abort the run when they fail.
MODULES="deps dirs dotfiles hypr bar tokens apps trackers tailscale remote-wsl passwords devtools jupyter nvim gcloud bash bengali cursor-agent hermes claude-plugins claude-skills agent-skills postgres mysql repos backup hindsight virt boot-agent"
CRITICAL="deps dirs dotfiles"

trap sudo_session_end EXIT
trap "sudo_session_end; exit 130" INT TERM
sudo_session_begin

OK_LIST=""; FAIL_LIST=""; SKIP_LIST=""
for _m in $MODULES; do
  if should_skip "$_m"; then
    log "skip: $_m"
    SKIP_LIST="$SKIP_LIST $_m"
    continue
  fi
  log "==> $_m"
  _fn="install_$(printf '%s' "$_m" | tr '-' '_')"
  # Each module runs in its own subshell: a die/exit fails that module only.
  set +e
  ( set -e; "$_fn" )
  _rc=$?
  set -e
  if [ "$_rc" -eq 0 ]; then
    OK_LIST="$OK_LIST $_m"
  else
    FAIL_LIST="$FAIL_LIST $_m"
    warn "module failed: $_m (exit $_rc)"
    for _c in $CRITICAL; do
      if [ "$_c" = "$_m" ]; then
        warn "critical module failed — aborting"
        break 2
      fi
    done
  fi
done

log ""
log "==== bootstrap summary ===="
log "ok:     ${OK_LIST:-<none>}"
log "skip:   ${SKIP_LIST:-<none>}"
log "failed: ${FAIL_LIST:-<none>}"
[ -n "${BOOTSTRAP_LOG:-}" ] && log "log:    $BOOTSTRAP_LOG"

if [ -n "$FAIL_LIST" ]; then
  log "re-run only the failed ones with: SKIP=\"<everything else>\" ./install/main.sh"
  exit 1
fi
log "bootstrap complete"
log "next: ./install/test.sh ; SUPER+SHIFT+H Hermes ; SUPER+SHIFT+I Bangla"

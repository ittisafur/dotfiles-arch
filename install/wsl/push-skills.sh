#!/bin/sh
# Run on Omarchy: rsync ~/Projects/agent-skills to WSL, then re-link on remote.
# Usage:
#   ./install/wsl/push-skills.sh
#   REMOTE_WSL_SSH=wsl ./install/wsl/push-skills.sh

set -eu

REMOTE_WSL_SSH=${REMOTE_WSL_SSH:-wsl}
SRC="${HOME}/Projects/agent-skills"

log() { printf '%s\n' "$*"; }
warn() { printf 'warn: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

need_cmd rsync
need_cmd ssh

[ -d "${SRC}/skills" ] || die "missing ${SRC}/skills — clone agent-skills first"

log "rsync ${SRC}/ -> ${REMOTE_WSL_SSH}:Projects/agent-skills/ (names only)"
ssh -o BatchMode=yes "$REMOTE_WSL_SSH" 'mkdir -p "$HOME/Projects/agent-skills"'
rsync -az --delete \
  --exclude '.git/' \
  --exclude '.git' \
  "${SRC}/" \
  "${REMOTE_WSL_SSH}:Projects/agent-skills/"

# List skill names only
log "remote skills:"
ssh -o BatchMode=yes "$REMOTE_WSL_SSH" \
  'find "$HOME/Projects/agent-skills/skills" -mindepth 1 -maxdepth 1 -type d -printf "  %f\n" 2>/dev/null | sort'

log "link-skills on remote"
ssh -o BatchMode=yes "$REMOTE_WSL_SSH" \
  'bash "$HOME/Projects/agent-skills/link-skills.sh"'

log "done. Verify: ssh wsl 'ls -l ~/.claude/skills/itti-bootstrap ~/.hermes/skills/itti-bootstrap'"

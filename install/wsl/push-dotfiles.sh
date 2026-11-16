#!/bin/sh
# Run on Omarchy: rsync dotfiles to WSL and re-stow (wslp, tmux, lazyvim, bash, …).
# Usage:
#   ./install/wsl/push-dotfiles.sh
#   REMOTE_WSL_SSH=wsl ./install/wsl/push-dotfiles.sh
#   WITH_TOKENS=1 WITH_SKILLS=1 ./install/wsl/push-dotfiles.sh
#   SKIP_REMOTE_STOW=1 ./install/wsl/push-dotfiles.sh   # rsync only
#   INCLUDE_GIT=1 ./install/wsl/push-dotfiles.sh        # sync .git/ (default excludes .git/)

set -eu

SCRIPT_DIR=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
DOTFILES_ROOT=$(CDPATH= cd -P -- "$SCRIPT_DIR/../.." && pwd)
REMOTE_WSL_SSH=${REMOTE_WSL_SSH:-wsl}

log() { printf '%s\n' "$*"; }
warn() { printf 'warn: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

need_cmd rsync
need_cmd ssh

_excludes=""
if [ "${INCLUDE_GIT:-0}" != 1 ]; then
  _excludes="--exclude .git/"
fi

if [ "${INCLUDE_GIT:-0}" = 1 ]; then
  log "rsync ${DOTFILES_ROOT}/ -> ${REMOTE_WSL_SSH}:dotfiles/ (no --delete; including .git/)"
else
  log "rsync ${DOTFILES_ROOT}/ -> ${REMOTE_WSL_SSH}:dotfiles/ (no --delete; excluding .git/)"
fi
ssh -o BatchMode=yes "$REMOTE_WSL_SSH" 'mkdir -p "$HOME/dotfiles"'
# shellcheck disable=SC2086
rsync -a $_excludes "${DOTFILES_ROOT}/" "${REMOTE_WSL_SSH}:dotfiles/"

if [ "${WITH_TOKENS:-0}" = 1 ]; then
  log "WITH_TOKENS=1 — running push-tokens.sh"
  "$SCRIPT_DIR/push-tokens.sh"
fi

if [ "${WITH_SKILLS:-0}" = 1 ]; then
  log "WITH_SKILLS=1 — running push-skills.sh"
  "$SCRIPT_DIR/push-skills.sh"
fi

if [ "${SKIP_REMOTE_STOW:-0}" != 1 ]; then
  log "re-stow on remote: install/wsl/dev-shell.sh"
  ssh -o BatchMode=yes "$REMOTE_WSL_SSH" \
    'cd "$HOME/dotfiles" && ./install/wsl/dev-shell.sh'
else
  log "SKIP_REMOTE_STOW=1 — skipping remote dev-shell.sh"
fi

if [ -x "$HOME/.local/bin/wslp" ]; then
  log "local: $HOME/.local/bin/wslp is executable"
else
  warn "local wslp missing — re-stow bin on Omarchy: stow -R bin (from $DOTFILES_ROOT)"
fi

log "remote verify"
if ssh -o BatchMode=yes "$REMOTE_WSL_SSH" \
  'test -f "$HOME/dotfiles/bin/.local/bin/wslp" \
    && test -f "$HOME/.config/nvim/lua/config/remote_clipboard.lua" \
    && grep -q "Never query" "$HOME/.config/nvim/lua/config/remote_clipboard.lua"'; then
  log "remote: wslp source + remote_clipboard.lua OK"
else
  warn "remote verify failed — re-run dev-shell.sh on WSL or check rsync"
fi

log ""
log "Clipboard day-one (Omarchy):"
log "  images/files → wslp  or  SUPER+ALT+V"
log "  text in foot SSH   → Ctrl+Shift+V (or Shift+Insert)"
log "  tmux on WSL        → foot paste; optional: wslp --tmux-text from Omarchy"
log "done."

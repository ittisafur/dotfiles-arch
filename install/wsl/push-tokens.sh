#!/bin/sh
# Run on Omarchy: copy ~/.tokens to WSL over SSH. Never prints token values.
# Usage:
#   ./install/wsl/push-tokens.sh
#   REMOTE_WSL_SSH=wsl ./install/wsl/push-tokens.sh
#
# Also hardens local ~/.tokens permissions (700 dir / 600 files).

set -eu

SCRIPT_DIR=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
REMOTE_WSL_SSH=${REMOTE_WSL_SSH:-wsl}
TOKENS_DIR="${HOME}/.tokens"

log() { printf '%s\n' "$*"; }
warn() { printf 'warn: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "missing required command: $1"
}

need_cmd tar
need_cmd ssh

if [ ! -d "$TOKENS_DIR" ]; then
  die "missing $TOKENS_DIR — create with: token-set github"
fi

chmod 700 "$TOKENS_DIR"
# Harden files (names only logged)
_count=0
for _f in "$TOKENS_DIR"/.* "$TOKENS_DIR"/*; do
  [ -e "$_f" ] || continue
  _base=$(basename "$_f")
  case "$_base" in
    .|..) continue ;;
  esac
  if [ -f "$_f" ]; then
    chmod 600 "$_f"
    log "local: $_base (600)"
    _count=$((_count + 1))
  fi
done
[ "$_count" -gt 0 ] || die "no token files under $TOKENS_DIR"

_git_name=$(git config --global --get user.name 2>/dev/null || true)
_git_email=$(git config --global --get user.email 2>/dev/null || true)

log "pushing ~/.tokens -> ${REMOTE_WSL_SSH}:~/.tokens (names only)"
tar -C "$HOME" -cf - .tokens | ssh -o BatchMode=yes "$REMOTE_WSL_SSH" \
  'umask 077; tar -C "$HOME" -xf -; chmod 700 "$HOME/.tokens"; find "$HOME/.tokens" -type f -exec chmod 600 {} +; printf "remote files:\n"; find "$HOME/.tokens" -type f -printf "  %f\n"'

# Pass git identity for WSL bootstrap (name/email only; never tokens)
if [ -n "$_git_name" ] || [ -n "$_git_email" ]; then
  log "writing git identity hint on remote (name/email only)"
  printf '%s\n' "$_git_name" | ssh -o BatchMode=yes "$REMOTE_WSL_SSH" \
    'cat > "$HOME/.tokens/.git_user_name.tmp" && chmod 600 "$HOME/.tokens/.git_user_name.tmp"'
  printf '%s\n' "$_git_email" | ssh -o BatchMode=yes "$REMOTE_WSL_SSH" \
    'cat > "$HOME/.tokens/.git_user_email.tmp" && chmod 600 "$HOME/.tokens/.git_user_email.tmp"'
fi

log "done. On WSL, run: cd ~/dotfiles && ./install/wsl/bootstrap.sh"
log "  (or re-run after syncing dotfiles)"

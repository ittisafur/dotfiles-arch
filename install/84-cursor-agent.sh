# shellcheck shell=sh
# Apply local cursor-agent Linux clipboard image-paste patch when the CLI is present.
# Vendor updates wipe dist-package; re-run: cursor-agent-clipboard-patch

install_cursor_agent() {
  if ! command -v cursor-agent >/dev/null 2>&1 \
    && [ ! -x "$HOME/.local/bin/cursor-agent" ] \
    && [ ! -x "$HOME/.local/bin/agent" ]; then
    log "cursor-agent not installed — skip clipboard patch"
    return 0
  fi

  _patch=
  if [ -x "$HOME/.local/bin/cursor-agent-clipboard-patch" ]; then
    _patch=$HOME/.local/bin/cursor-agent-clipboard-patch
  elif [ -n "${DOTFILES_ROOT:-}" ] && [ -x "$DOTFILES_ROOT/bin/.local/bin/cursor-agent-clipboard-patch" ]; then
    _patch=$DOTFILES_ROOT/bin/.local/bin/cursor-agent-clipboard-patch
  elif command -v cursor-agent-clipboard-patch >/dev/null 2>&1; then
    _patch=$(command -v cursor-agent-clipboard-patch)
  else
    warn "cursor-agent-clipboard-patch missing (stow bin package)"
    return 0
  fi

  log "cursor-agent clipboard patch: $_patch"
  "$_patch" || warn "cursor-agent-clipboard-patch failed (Ctrl+V image paste may miss)"
}

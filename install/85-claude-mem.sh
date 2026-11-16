# shellcheck shell=sh
# Install Claude-Mem (persistent agent memory) for Cursor + Claude Code.

install_claude_mem() {
  need_cmd npx
  # claude-mem bootstraps bun, which needs unzip (absent on minimal Arch images).
  _repo_add unzip

  export PATH="$HOME/.local/bin:$PATH"

  log "installing claude-mem for cursor (provider=claude, local)"
  CI=1 npx --yes claude-mem install --ide cursor --provider claude --runtime worker \
    || warn "claude-mem cursor install reported errors"

  log "installing claude-mem for claude-code"
  CI=1 npx --yes claude-mem install --ide claude-code --provider claude --runtime worker \
    || warn "claude-mem claude-code install reported errors"

  # Ensure hook launcher on PATH
  if [ -x "$HOME/.local/bin/claude-mem" ]; then
    log "claude-mem launcher: $HOME/.local/bin/claude-mem"
  else
    warn "claude-mem not on ~/.local/bin — re-run: npx claude-mem install"
  fi

  log "starting claude-mem worker"
  npx --yes claude-mem start >/dev/null 2>&1 || claude-mem start >/dev/null 2>&1 || \
    warn "worker start failed — run: npx claude-mem doctor && npx claude-mem start"

  if npx --yes claude-mem status >/dev/null 2>&1 || claude-mem status >/dev/null 2>&1; then
    log "claude-mem worker is up (http://127.0.0.1:37700)"
  else
    warn "claude-mem status failed"
  fi

  # Persist a tiny bash helper note in aliases if missing
  if [ -f "$DOTFILES_ROOT/bash/.config/bash/aliases.sh" ] && \
    ! grep -Fq 'claude-mem' "$DOTFILES_ROOT/bash/.config/bash/aliases.sh"; then
    printf '\nalias claude-mem-ui='\''xdg-open http://127.0.0.1:37700'\''\n' \
      >>"$DOTFILES_ROOT/bash/.config/bash/aliases.sh"
  fi
}

# shellcheck shell=sh
# Full Hermes Agent setup (desktop app + CLI runtime under ~/.hermes).

install_hermes() {
  need_cmd omarchy

  # Install Hermes Desktop + self-updating agent runtime (provides `hermes`).
  if command -v hermes >/dev/null 2>&1 && omarchy install hermes cli --check >/dev/null 2>&1; then
    log "Hermes CLI already healthy"
  else
    log "installing Hermes Desktop + CLI (omarchy install hermes cli --now)"
    omarchy install hermes cli --now || die "Hermes install failed"
  fi

  # Ensure desktop package is present (cli --now usually pulls it).
  if ! pacman -Q hermes-desktop >/dev/null 2>&1; then
    log "pkg: hermes-desktop"
    omarchy pkg add hermes-desktop || warn "hermes-desktop package missing"
  else
    log "present: hermes-desktop"
  fi

  HERMES_HOME="${HERMES_HOME:-$HOME/.hermes}"
  ensure_dir "$HERMES_HOME"
  ensure_dir "$HERMES_HOME/skills"

  # Persist Omarchy skills into Hermes skill dir (idempotent symlinks).
  for _skill in omarchy diagnose-crash; do
    _src="/usr/share/omarchy/default/agents/skills/$_skill"
    _dst="$HERMES_HOME/skills/$_skill"
    if [ -d "$_src" ] && [ ! -e "$_dst" ]; then
      ln -s "$_src" "$_dst"
      log "linked Hermes skill: $_skill"
    fi
  done

  # Also mirror user Claude/Cursor skills if present
  if [ -d "$HOME/.claude/skills" ]; then
    for _s in "$HOME/.claude/skills"/*; do
      [ -e "$_s" ] || continue
      _name=$(basename "$_s")
      _dst="$HERMES_HOME/skills/$_name"
      if [ ! -e "$_dst" ]; then
        ln -s "$_s" "$_dst"
        log "linked Hermes skill from ~/.claude/skills: $_name"
      fi
    done
  fi

  # Lightweight local config note (no secrets) — Hermes reads ~/.hermes
  _cfg="$HERMES_HOME/omarchy-bootstrap.json"
  if [ ! -f "$_cfg" ]; then
    cat >"$_cfg" <<EOF
{
  "managed_by": "dotfiles-arch/install/86-hermes.sh",
  "skills_dir": "$HERMES_HOME/skills",
  "cli": "hermes",
  "desktop": "hermes-desktop",
  "notes": "Update with: hermes update. Launch: SUPER+SHIFT+H or hermes-desktop."
}
EOF
    log "wrote $_cfg"
  fi

  # Put hermes early on PATH reminder via bash aliases
  if [ -f "$DOTFILES_ROOT/bash/.config/bash/aliases.sh" ] && \
    ! grep -Fq 'hermes-desktop' "$DOTFILES_ROOT/bash/.config/bash/aliases.sh"; then
    printf '\nalias hermes-ui='\''hermes-desktop'\''\n' >>"$DOTFILES_ROOT/bash/.config/bash/aliases.sh"
  fi

  if command -v hermes >/dev/null 2>&1; then
    log "hermes: $(hermes --version 2>/dev/null || printf 'ok')"
  else
    warn "hermes not on PATH yet — open a new shell or check ~/.local/bin/hermes"
  fi

  # Persist default agent via stowed omarchy/.config/omarchy/defaults/agent (= hermes).
  # Also write/refresh the live path when not a symlink yet.
  ensure_dir "$HOME/.config/omarchy/defaults"
  if [ ! -L "$HOME/.config/omarchy/defaults/agent" ]; then
    printf 'hermes\n' >"$HOME/.config/omarchy/defaults/agent"
    log "set ~/.config/omarchy/defaults/agent -> hermes"
  else
    log "default agent file already managed by stow: $(cat "$HOME/.config/omarchy/defaults/agent" 2>/dev/null)"
  fi
}

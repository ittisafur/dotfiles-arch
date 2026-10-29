# shellcheck shell=sh
# Wire personal bash layer into Omarchy's ~/.bashrc; keep login shell as bash.

BASHRC="${HOME}/.bashrc"
MARKER='# >>> dotfiles-arch bash >>>'
END_MARKER='# <<< dotfiles-arch bash <<<'
SOURCE_LINE='[ -r "$HOME/.config/bash/rc" ] && . "$HOME/.config/bash/rc"'

install_bash() {
  need_cmd bash

  # Prefer bash login shell (Omarchy default / DHH style).
  _bash_path=$(command -v bash)
  _current=$(getent passwd "${USER:-$(id -un)}" | awk -F: '{print $7}')
  if [ "$_current" != "$_bash_path" ]; then
    log "setting login shell to bash"
    chsh -s "$_bash_path" || warn "chsh failed — run: chsh -s $_bash_path"
  else
    log "login shell already bash"
  fi

  if [ ! -f "$HOME/.config/bash/rc" ]; then
    die "missing ~/.config/bash/rc — stow bash package first"
  fi

  if [ ! -f "$BASHRC" ]; then
    die "missing $BASHRC"
  fi

  if grep -Fq "$MARKER" "$BASHRC"; then
    log "bashrc already sources personal bash layer"
  else
    log "appending personal bash source to ~/.bashrc"
    {
      printf '\n%s\n' "$MARKER"
      printf '%s\n' "$SOURCE_LINE"
      printf '%s\n' "$END_MARKER"
    } >>"$BASHRC"
  fi

  log "bash layer ready (aliases, functions, tokens, mise)"
}

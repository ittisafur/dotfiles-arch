# shellcheck shell=sh
# Wire personal bash layer into Omarchy's ~/.bashrc; history + ble.sh autosuggest.

BASHRC="${HOME}/.bashrc"
MARKER='# >>> dotfiles-arch bash >>>'
END_MARKER='# <<< dotfiles-arch bash <<<'
SOURCE_LINE='[ -r "$HOME/.config/bash/rc" ] && . "$HOME/.config/bash/rc"'

_install_blesh() {
  # Fish/zsh-like autosuggestions for bash
  _ble="$HOME/.local/share/blesh/ble.sh"
  if [ -r "$_ble" ]; then
    log "ble.sh present"
    return 0
  fi
  need_cmd git
  ensure_dir "$HOME/.local/share"
  log "installing ble.sh (bash autosuggestions)"
  _src="${TMPDIR:-/tmp}/blesh-src-$$"
  rm -rf "$_src"
  if git clone --recursive --depth=1 --quiet \
    https://github.com/akinomyoga/ble.sh.git "$_src"; then
    make -C "$_src" install PREFIX="$HOME/.local" >/dev/null 2>&1 \
      || make -C "$_src" install PREFIX="$HOME/.local" || true
    rm -rf "$_src"
  else
    warn "ble.sh clone failed"
  fi
  if [ -r "$_ble" ]; then
    log "ble.sh ready: $_ble"
  else
    warn "ble.sh missing after install"
  fi
}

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

  _repo_add_safe() {
    if command -v omarchy >/dev/null 2>&1 && ! pacman -Q "$1" >/dev/null 2>&1; then
      omarchy pkg add "$1" 2>/dev/null || true
    fi
  }
  _repo_add_safe bash-completion

  _install_blesh

  log "bash layer ready (aliases, history, ble.sh autosuggest, tokens, mise)"
}

#!/bin/sh
# WSL Ubuntu: stow bash/tmux/lazyvim/mise/bin, wire bash login shell, tokens, gh, agents.
# Invoked from install/wsl/bootstrap.sh (or run alone).
# Skip with SKIP_DEV_SHELL=1 from bootstrap.

set -eu

SCRIPT_DIR=$(CDPATH= cd -P -- "$(dirname "$0")" && pwd)
DOTFILES_ROOT=$(CDPATH= cd -P -- "$SCRIPT_DIR/../.." && pwd)
export DOTFILES_ROOT

# shellcheck disable=SC1091
. "$DOTFILES_ROOT/install/lib.sh"
# shellcheck disable=SC1091
. "$DOTFILES_ROOT/install/50-tokens.sh"

BASHRC="${HOME}/.bashrc"
MARKER='# >>> dotfiles-arch bash >>>'
END_MARKER='# <<< dotfiles-arch bash <<<'
SOURCE_LINE='[ -r "$HOME/.config/bash/rc" ] && . "$HOME/.config/bash/rc"'
STOW_PACKAGES="bin bash lazyvim mise tmux"

_backup_if_real() {
  _p=$1
  if [ -e "$_p" ] && [ ! -L "$_p" ]; then
    backup_path "$_p"
  fi
}

_stow_one() {
  _pkg=$1
  if [ ! -d "$DOTFILES_ROOT/$_pkg" ]; then
    warn "package missing, skip stow: $_pkg"
    return 0
  fi
  log "stow $_pkg"
  if ! stow -d "$DOTFILES_ROOT" -t "$HOME" -R "$_pkg" 2>/tmp/wsl-stow.err; then
    warn "stow conflict for $_pkg; backing up targets"
    # shellcheck disable=SC2013
    while IFS= read -r line; do
      case "$line" in
        *existing\ target\ is\ not\ owned\ by\ stow*|*existing\ target\ is\ neither*)
          _conflict=$(printf '%s\n' "$line" | sed -n 's/.*: //p')
          if [ -n "$_conflict" ] && [ -e "$HOME/$_conflict" ]; then
            backup_path "$HOME/$_conflict"
          fi
          ;;
      esac
    done </tmp/wsl-stow.err
    stow -d "$DOTFILES_ROOT" -t "$HOME" -R "$_pkg" || warn "stow failed: $_pkg"
  fi
}

_ensure_path_local() {
  ensure_dir "$HOME/.local/bin"
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH"; export PATH ;;
  esac
}

_ensure_apt() {
  _ensure_path_local
  # Prefer already-available stow (e.g. ~/.local from source) over apt.
  _pkgs=""
  for _p in build-essential unzip bash-completion make; do
    if ! dpkg -s "$_p" >/dev/null 2>&1; then
      _pkgs="$_pkgs $_p"
    fi
  done
  if ! command -v stow >/dev/null 2>&1; then
    _pkgs="$_pkgs stow"
  else
    log "present: stow ($(command -v stow))"
  fi
  if [ -z "$_pkgs" ]; then
    log "present: apt deps already satisfied"
    return 0
  fi
  if ! command -v sudo >/dev/null 2>&1; then
    warn "sudo missing; cannot apt install:$_pkgs"
    return 0
  fi
  if ! sudo -n true 2>/dev/null; then
    warn "sudo needs a password — install manually: sudo apt install$_pkgs"
    warn "  or install GNU stow to ~/.local without sudo"
    # Continue if stow exists anyway
    command -v stow >/dev/null 2>&1 || die "stow required"
    return 0
  fi
  log "apt: install$_pkgs"
  sudo apt-get update -qq
  # shellcheck disable=SC2086
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq $_pkgs
}

_check_nvim() {
  if ! command -v nvim >/dev/null 2>&1; then
    warn "nvim missing — install Neovim ≥0.11 (snap/appimage) before LazyVim"
    return 0
  fi
  _ver=$(nvim --version 2>/dev/null | head -n1)
  log "present: $_ver"
  case "$_ver" in
    *v0.1[1-9]*|*v0.[2-9]*|*v[1-9]*) ;;
    *) warn "nvim may be too old for LazyVim (want ≥0.11): $_ver" ;;
  esac
}

_install_blesh() {
  _ble="$HOME/.local/share/blesh/ble.sh"
  if [ -r "$_ble" ]; then
    log "present: ble.sh"
    return 0
  fi
  need_cmd git
  ensure_dir "$HOME/.local/share"
  log "installing ble.sh"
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
    log "ble.sh ready"
  else
    warn "ble.sh missing after install"
  fi
}

_wire_bashrc() {
  if [ ! -f "$HOME/.config/bash/rc" ]; then
    warn "missing ~/.config/bash/rc — stow bash first"
    return 0
  fi
  if [ ! -f "$BASHRC" ]; then
    touch "$BASHRC"
  fi
  if grep -Fq "$MARKER" "$BASHRC"; then
    log "present: bashrc sources personal layer"
  else
    log "appending personal bash source to ~/.bashrc"
    {
      printf '\n%s\n' "$MARKER"
      printf '%s\n' "$SOURCE_LINE"
      printf '%s\n' "$END_MARKER"
    } >>"$BASHRC"
  fi
}

_set_login_bash() {
  _bash_path=$(command -v bash)
  _user=${USER:-$(id -un)}
  _current=$(getent passwd "$_user" | awk -F: '{print $7}')
  if [ "$_current" = "$_bash_path" ] || [ "$_current" = /bin/bash ] || [ "$_current" = /usr/bin/bash ]; then
    log "present: login shell bash ($_current)"
    return 0
  fi
  log "setting login shell to bash (was $_current)"
  if command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    sudo chsh -s "$_bash_path" "$_user" || warn "chsh failed — run: sudo chsh -s $_bash_path $_user"
  elif chsh -s "$_bash_path" </dev/null 2>/dev/null; then
    log "chsh ok"
  else
    warn "chsh needs a password — run once: chsh -s $_bash_path"
    warn "  until then use: ssh wsl 'bash -lic \"…\"' or: exec bash -l"
  fi
}

_scrub_zshrc_secrets() {
  _zshrc="$HOME/.zshrc"
  [ -f "$_zshrc" ] || return 0
  # Comment out live Cloudflare token lines (now provided by ~/.tokens/.cf_itti).
  if grep -qE '^[[:space:]]*export[[:space:]]+CLOUDFLARE_API_TOKEN=' "$_zshrc"; then
    log "commenting CLOUDFLARE_API_TOKEN in ~/.zshrc (use ~/.tokens/.cf_itti)"
    _tmp="${_zshrc}.tmp.$$"
    sed -E 's/^([[:space:]]*)export[[:space:]]+CLOUDFLARE_API_TOKEN=/\1# export CLOUDFLARE_API_TOKEN=/' \
      "$_zshrc" >"$_tmp"
    mv "$_tmp" "$_zshrc"
  fi
  # Move other *_TOKEN / *_API_KEY exports into ~/.env if not already there.
  ensure_dir "$(dirname "$HOME/.env")"
  touch "$HOME/.env"
  chmod 600 "$HOME/.env"
  grep -E '^[[:space:]]*export[[:space:]]+[A-Z0-9_]*(TOKEN|API_KEY)=' "$_zshrc" 2>/dev/null |
    while IFS= read -r _line; do
      _assign=$(printf '%s\n' "$_line" | sed -E 's/^[[:space:]]*export[[:space:]]+//')
      _key=${_assign%%=*}
      case "$_key" in
        CLOUDFLARE_API_TOKEN) continue ;;
      esac
      if grep -qE "^${_key}=" "$HOME/.env" 2>/dev/null; then
        log "present: ~/.env already has $_key"
      else
        log "moving $_key from ~/.zshrc -> ~/.env (value not logged)"
        printf '%s\n' "$_assign" >>"$HOME/.env"
      fi
      _tmp="${_zshrc}.tmp.$$"
      sed -E "s|^([[:space:]]*)export[[:space:]]+${_key}=|\\1# export ${_key}=|" \
        "$_zshrc" >"$_tmp"
      mv "$_tmp" "$_zshrc"
    done
}

_ensure_git_identity() {
  _name=$(git config --global --get user.name 2>/dev/null || true)
  _email=$(git config --global --get user.email 2>/dev/null || true)
  if [ -z "$_name" ] && [ -r "$HOME/.tokens/.git_user_name.tmp" ]; then
    _name=$(tr -d '\n' <"$HOME/.tokens/.git_user_name.tmp")
  fi
  if [ -z "$_email" ] && [ -r "$HOME/.tokens/.git_user_email.tmp" ]; then
    _email=$(tr -d '\n' <"$HOME/.tokens/.git_user_email.tmp")
  fi
  if [ -z "$(git config --global --get user.name 2>/dev/null || true)" ] && [ -n "$_name" ]; then
    git config --global user.name "$_name"
    log "git user.name=$_name"
  else
    log "present: git user.name=$(git config --global --get user.name 2>/dev/null || echo unset)"
  fi
  if [ -z "$(git config --global --get user.email 2>/dev/null || true)" ] && [ -n "$_email" ]; then
    git config --global user.email "$_email"
    log "git user.email=$_email"
  else
    log "present: git user.email=$(git config --global --get user.email 2>/dev/null || echo unset)"
  fi
  rm -f "$HOME/.tokens/.git_user_name.tmp" "$HOME/.tokens/.git_user_email.tmp"
}

_ensure_gh_auth() {
  if ! command -v gh >/dev/null 2>&1; then
    warn "gh missing — skip auth"
    return 0
  fi
  if [ ! -r "$HOME/.tokens/.github" ]; then
    warn "missing ~/.tokens/.github — run push-tokens.sh from Omarchy first"
    return 0
  fi
  if env -u GITHUB_TOKEN gh auth status >/dev/null 2>&1; then
    log "present: gh already authenticated"
  else
    log "gh auth login --with-token (from ~/.tokens/.github)"
    if env -u GITHUB_TOKEN gh auth login --hostname github.com --git-protocol https \
      --with-token <"$HOME/.tokens/.github"; then
      log "gh auth login ok"
    else
      warn "gh auth login failed"
      return 0
    fi
  fi
  env -u GITHUB_TOKEN gh auth setup-git || warn "gh auth setup-git failed"
}

_ensure_cursor_agent() {
  ensure_dir "$HOME/.local/bin"
  case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) PATH="$HOME/.local/bin:$PATH"; export PATH ;;
  esac

  if command -v cursor-agent >/dev/null 2>&1; then
    log "present: cursor-agent $(cursor-agent --version 2>/dev/null | head -n1)"
    log "cursor-agent update (best-effort)"
    cursor-agent update >/dev/null 2>&1 || warn "cursor-agent update failed/skipped"
  else
    log "installing cursor-agent"
    curl -fsS https://cursor.com/install | bash || warn "cursor-agent install failed"
  fi
  if command -v cursor-agent >/dev/null 2>&1; then
    log "cursor-agent: $(cursor-agent --version 2>/dev/null | head -n1)"
  fi
}

main() {
  log "==> wsl dev-shell (user=$(id -un) root=$DOTFILES_ROOT)"

  if [ ! -d "$DOTFILES_ROOT/.git" ] && [ ! -f "$DOTFILES_ROOT/install/wsl/dev-shell.sh" ]; then
    die "DOTFILES_ROOT does not look like the repo: $DOTFILES_ROOT"
  fi

  _ensure_apt
  _check_nvim

  # Pre-backup known conflicts before stow
  ensure_dir "$HOME/.config/bash"
  ensure_dir "$HOME/.config/tmux"
  ensure_dir "$HOME/.config/mise"
  for _f in rc aliases.sh functions.sh tmux-dev.sh progress.sh; do
    _backup_if_real "$HOME/.config/bash/$_f"
  done
  _backup_if_real "$HOME/.config/tmux/tmux.conf"
  _backup_if_real "$HOME/.config/mise/config.toml"
  if [ -e "$HOME/.config/nvim" ] && [ ! -L "$HOME/.config/nvim" ]; then
    backup_path "$HOME/.config/nvim"
  fi

  for _pkg in $STOW_PACKAGES; do
    _stow_one "$_pkg"
  done

  _wire_bashrc
  _install_blesh
  _set_login_bash
  _scrub_zshrc_secrets

  # Tokens → exports.sh + gh
  if [ -d "$HOME/.tokens" ]; then
    chmod 700 "$HOME/.tokens" 2>/dev/null || true
    find "$HOME/.tokens" -type f -exec chmod 600 {} + 2>/dev/null || true
    install_tokens
  else
    warn "no ~/.tokens — run ./install/wsl/push-tokens.sh from Omarchy"
  fi
  _ensure_git_identity
  _ensure_gh_auth
  _ensure_cursor_agent

  if [ "${SKIP_AGENT_SKILLS:-}" = 1 ]; then
    log "skip: agent-skills (SKIP_AGENT_SKILLS=1)"
  elif [ -f "$DOTFILES_ROOT/install/wsl/agent-skills.sh" ]; then
    log "==> agent-skills"
    sh "$DOTFILES_ROOT/install/wsl/agent-skills.sh" || warn "agent-skills exited non-zero"
  else
    warn "missing install/wsl/agent-skills.sh"
  fi

  log "==> dev-shell done"
  log "next: open a new SSH session (bash login), then:"
  log "  t                 # tmux Work session"
  log "  tdl a             # nvim + cursor-agent + terminal"
  log "  ic | ix | icx     # opencode / claude layouts"
  log "first nvim may sync LazyVim plugins (network)."
  log "skills: /itti-bootstrap via ~/Projects/agent-skills (or ./install/wsl/push-skills.sh)"
}

main "$@"

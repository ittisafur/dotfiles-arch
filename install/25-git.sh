# shellcheck shell=sh
# Git identity from the dotfiles so the first commit on a new machine already has the right author.
# Stows the `git` package (~/.config/git/dotfiles.gitconfig) and adds an [include] to ~/.config/git/config
# (Omarchy ships that file as a plain file; it is kept, never replaced). With gh logged in, also wires the
# gh credential helper (HTTPS clones/pushes) — bootstrap.sh normally did that already.

# Expected identity = the one in the stowed dotfiles.gitconfig.
git_expected_email() {
  git config --file "$DOTFILES_ROOT/git/.config/git/dotfiles.gitconfig" --get user.email 2>/dev/null
}

# git_identity_check: the EFFECTIVE user.email (all scopes, as a commit would see it, outside any repo)
# must equal the dotfiles value. Git reads ~/.config/git/config first and ~/.gitconfig after it, so a
# ~/.gitconfig identity silently wins: warn about that. Returns 1 on mismatch.
git_identity_check() {
  _want=$(git_expected_email)
  _have=$(cd / && git config --get user.email 2>/dev/null || true)
  _origin=$(cd / && git config --show-origin --get user.email 2>/dev/null | cut -f1 || true)
  log "git identity: $(cd / && git config --get user.name 2>/dev/null) <$_have> (${_origin:-unset})"
  if [ -f "$HOME/.gitconfig" ]; then
    _hg=$(git config --file "$HOME/.gitconfig" --get user.email 2>/dev/null || true)
    if [ -n "$_hg" ] && [ "$_hg" != "$_want" ]; then
      warn "~/.gitconfig sets user.email=$_hg and overrides ~/.config/git (dotfiles: $_want): remove it there"
    fi
  fi
  if [ -z "$_want" ] || [ "$_have" != "$_want" ]; then
    warn "effective git user.email is '${_have:-<unset>}', expected '${_want:-<none in dotfiles.gitconfig>}'"
    return 1
  fi
  return 0
}

install_git() {
  need_cmd git
  need_cmd stow
  ensure_dir "$HOME/.config/git"
  stow --no-folding -d "$DOTFILES_ROOT" -t "$HOME" -R git || die "stow failed for git"
  _cfg="$HOME/.config/git/config"
  [ -e "$_cfg" ] || : >"$_cfg"
  if git config --file "$_cfg" --get-all include.path 2>/dev/null | grep -qx 'dotfiles.gitconfig'; then
    log "git: include present in $_cfg"
  else
    # Appended last, so the dotfiles identity wins over whatever Omarchy's first-run wrote.
    git config --file "$_cfg" --add include.path dotfiles.gitconfig
    log "git: added [include] dotfiles.gitconfig to $_cfg"
  fi
  _id_ok=0
  git_identity_check || _id_ok=1
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    git config --global --get-regexp '^credential\..*github\.com.*\.helper$' 2>/dev/null | grep -q 'gh' \
      || gh auth setup-git || warn "gh auth setup-git failed"
  else
    warn "gh not logged in: HTTPS clones of private repos may fail (gh auth login)"
  fi
  return "$_id_ok"
}

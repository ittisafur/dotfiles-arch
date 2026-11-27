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

# git_hooks_check: the effective core.hooksPath (set by dotfiles.gitconfig: ~/.git-hooks, stow package
# git-hooks) must be a directory of executable hooks, and the git-lfs hooks/filter in it need git-lfs.
# Warn-only: returns 0 always (a missing git-lfs would make every push/checkout hook exit 2).
git_hooks_check() {
  _hp=$(cd / && git config --type=path --get core.hooksPath 2>/dev/null || true)
  if [ -z "$_hp" ]; then
    warn "git: core.hooksPath unset (expected ~/.git-hooks from dotfiles.gitconfig)"
    return 0
  fi
  if [ ! -d "$_hp" ]; then
    warn "git: core.hooksPath=$_hp is not a directory (stow package git-hooks not applied?)"
    return 0
  fi
  for _h in "$_hp"/*; do
    [ -f "$_h" ] || continue
    [ -x "$_h" ] || warn "git: hook not executable: $_h"
  done
  if grep -ql 'git-lfs' "$_hp"/* 2>/dev/null && ! command -v git-lfs >/dev/null 2>&1; then
    warn "git: hooks in $_hp need git-lfs, which is not installed (git push and checkout hooks fail until it is)"
  fi
  return 0
}

# git_lfs_setup: git-lfs (one small repo package) + the user filters. The stowed global hooks (git-hooks) and
# [filter "lfs"] required = true make every push/checkout exit 2 on a machine without git-lfs, so this belongs in
# tier 1. Idempotent; warns, never fails. `git lfs install --skip-repo` only runs when the effective config has no
# lfs filter yet (dotfiles.gitconfig normally provides it once included, then there is nothing to write).
git_lfs_setup() {
  if ! command -v git-lfs >/dev/null 2>&1; then
    if command -v omarchy >/dev/null 2>&1; then
      _repo_add git-lfs
    else
      warn "git-lfs missing and no omarchy to install it: git push fails until it is installed (pacman -S git-lfs)"
    fi
  fi
  if ! command -v git-lfs >/dev/null 2>&1; then
    warn "git-lfs still missing: skipping 'git lfs install'"
    return 0
  fi
  if (cd / && git config --get filter.lfs.clean) >/dev/null 2>&1; then
    log "present: git lfs filters (user)"
    return 0
  fi
  log "git lfs install (user)"
  git lfs install --skip-repo || warn "git lfs install failed"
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
  git_lfs_setup
  git_hooks_check
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    git config --global --get-regexp '^credential\..*github\.com.*\.helper$' 2>/dev/null | grep -q 'gh' \
      || gh auth setup-git || warn "gh auth setup-git failed"
  else
    warn "gh not logged in: HTTPS clones of private repos may fail (gh auth login)"
  fi
  return "$_id_ok"
}

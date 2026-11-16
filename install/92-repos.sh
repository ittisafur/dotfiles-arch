# shellcheck shell=sh
# Clone the repos listed in install/repos.tsv that are missing. Never touches existing checkouts.
# Private repos need GitHub auth first (gh auth login --with-token from ~/.tokens/.github).
# Override the list with REPOS_FILE=... ; paths are relative to $HOME.

install_repos() {
  need_cmd git
  _file=${REPOS_FILE:-$INSTALL_DIR/repos.tsv}
  if [ ! -r "$_file" ]; then
    warn "no repo manifest: $_file"
    return 0
  fi
  _tab=$(printf '\t')
  _failed=0
  while IFS="$_tab" read -r _path _url; do
    case "$_path" in ''|'#'*) continue ;; esac
    [ -n "$_url" ] || continue
    _dest="$HOME/$_path"
    if [ -d "$_dest/.git" ]; then
      log "present: $_path"
      continue
    fi
    if [ -d "$_dest" ] && [ -n "$(ls -A "$_dest" 2>/dev/null)" ]; then
      log "left alone (exists, not a git checkout): $_path"
      continue
    fi
    ensure_dir "$(dirname "$_dest")"
    # A fresh machine has the GitHub token (gh credential helper) but no GitHub-authorized SSH key.
    case "$_url" in git@github.com:*) _url="https://github.com/${_url#git@github.com:}" ;; esac
    log "clone: $_path"
    if ! GIT_TERMINAL_PROMPT=0 git clone --quiet "$_url" "$_dest"; then
      warn "clone failed: $_path (private repo? run gh auth login / restore ~/.tokens first)"
      _failed=1
    fi
  done <"$_file"
  [ "$_failed" -eq 0 ]
}

# shellcheck shell=sh
# Clone the repos listed in install/repos.tsv that are missing. Never touches existing checkouts.
# Private repos need GitHub auth first (gh auth login --with-token from ~/.tokens/.github).
# Override the list with REPOS_FILE=... ; paths are relative to $HOME.
# Columns: path, URL, class (work|own|fork|ref; empty = own). Two modules share the manifest:
#   repos        (tier 1) work + own, in file order (work repos are listed first)
#   repos-extra  (tier 2) fork + ref (big forks, third-party reference clones)
# REPOS_CLASSES="work own fork ref" overrides the classes of either module.

# _repos_clone "classes..." : clone every listed repo whose class is in the list.
_repos_clone() {
  need_cmd git
  _classes=$1
  _file=${REPOS_FILE:-$INSTALL_DIR/repos.tsv}
  if [ ! -r "$_file" ]; then
    warn "no repo manifest: $_file"
    return 0
  fi
  _tab=$(printf '\t')
  _failed=0
  while IFS="$_tab" read -r _path _url _class _rest; do
    case "$_path" in ''|'#'*) continue ;; esac
    [ -n "$_url" ] || continue
    _class=${_class:-own}
    case " $_classes " in *" $_class "*) ;; *) continue ;; esac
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
    log "clone ($_class): $_path"
    if ! GIT_TERMINAL_PROMPT=0 git clone --quiet "$_url" "$_dest"; then
      warn "clone failed: $_path (private repo? run gh auth login / restore ~/.tokens first)"
      _failed=1
    fi
  done <"$_file"
  [ "$_failed" -eq 0 ]
}

install_repos() {
  _repos_clone "${REPOS_CLASSES:-work own}"
}

install_repos_extra() {
  _repos_clone "${REPOS_CLASSES:-fork ref}"
}

# Paths (relative to $HOME) of third-party clones: used by project-deps to leave them alone.
repos_third_party_paths() {
  _file=${REPOS_FILE:-$INSTALL_DIR/repos.tsv}
  [ -r "$_file" ] || return 0
  _tab=$(printf '\t')
  while IFS="$_tab" read -r _path _url _class _rest; do
    case "$_path" in ''|'#'*) continue ;; esac
    case "$_class" in fork|ref) printf '%s\n' "$_path" ;; esac
  done <"$_file"
}

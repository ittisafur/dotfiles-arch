# shellcheck shell=sh
# Clone the repos listed in install/repos.tsv that are missing. Never touches existing checkouts.
# Private repos need GitHub auth first (gh auth login --with-token from ~/.tokens/.github).
# Rows of the private overlay's repos.tsv (same format; see private.example/) are appended when it exists.
# REPOS_FILE=... replaces the whole list (tracked manifest and overlay); paths are relative to $HOME.
# Columns: path, URL, class (work|own|fork|ref; empty = own). Two modules share the manifest:
#   repos        (tier 1) work + own, in file order (work repos are listed first)
#   repos-extra  (tier 2) fork + ref (big forks, third-party reference clones)
# REPOS_CLASSES="work own fork ref" overrides the classes of either module.

# _repos_rows: the manifest lines (tracked file, then the private overlay), or only REPOS_FILE when set.
_repos_rows() {
  if [ -n "${REPOS_FILE:-}" ]; then
    [ -r "$REPOS_FILE" ] || { warn "no repo manifest: $REPOS_FILE"; return 0; }
    cat "$REPOS_FILE"; printf '\n'
    return 0
  fi
  [ -r "$INSTALL_DIR/repos.tsv" ] || warn "no repo manifest: $INSTALL_DIR/repos.tsv"
  for _rf in "$INSTALL_DIR/repos.tsv" "$(private_dir)/repos.tsv"; do
    [ -r "$_rf" ] && { cat "$_rf"; printf '\n'; }   # the newline guards a file without a final one
  done
  return 0
}

# _repos_clone "classes..." : clone every listed repo whose class is in the list.
_repos_clone() {
  need_cmd git
  _classes=$1
  _tab=$(printf '\t')
  _failed=0
  # A here-document, not a pipe: the loop must run in this shell so _failed survives it.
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
    if ! GIT_TERMINAL_PROMPT=0 git clone --quiet "$_url" "$_dest" </dev/null; then
      warn "clone failed: $_path (private repo? run gh auth login / restore ~/.tokens first)"
      _failed=1
    fi
  done <<EOF
$(_repos_rows)
EOF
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
  _tab=$(printf '\t')
  _repos_rows | while IFS="$_tab" read -r _path _url _class _rest; do
    case "$_path" in ''|'#'*) continue ;; esac
    case "$_class" in fork|ref) printf '%s\n' "$_path" ;; esac
  done
}

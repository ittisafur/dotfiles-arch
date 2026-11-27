#!/bin/sh
# Host-drift regression: the mise / omarchy / git / git-hooks stow packages must reproduce the primary
# machine's settings on a fresh HOME, and the installer must cope with plain files already in the way.
# Everything runs in a temp HOME against a temp copy of the packages; the real $HOME is never touched.
# Usage: ./install/tests/drift.sh   (skips cleanly without stow or git)
set -u
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}
fail=0
ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*" >&2; fail=1; }
info() { printf 'info- %s\n' "$*"; }
command -v stow >/dev/null 2>&1 || { printf 'skip- stow not installed\n'; exit 0; }
command -v git >/dev/null 2>&1 || { printf 'skip- git not installed\n'; exit 0; }

T=$(mktemp -d "${TMPDIR:-/tmp}/drift.XXXXXX") || exit 1
trap 'rm -rf "$T"' EXIT INT TERM

# --- static guards on the repo files (no HOME needed) ------------------------------------------
for f in mise/.config/mise/config.toml omarchy/.config/omarchy/shell.json git/.config/git/dotfiles.gitconfig \
  git-hooks/.git-hooks/commit-msg; do
  if grep -nE '/home/[a-z]|/Users/[a-z]|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_|AKIA[0-9A-Z]{12,}' "$ROOT/$f" >/dev/null 2>&1; then
    bad "$f holds a host-absolute path or token-like value"
  else
    ok "$f: no host-absolute path or token-like value"
  fi
done
if command -v python3 >/dev/null 2>&1; then
  python3 -I -c 'import json,sys; json.load(open(sys.argv[1]))' "$ROOT/omarchy/.config/omarchy/shell.json" 2>/dev/null \
    && ok "shell.json is valid JSON" || bad "shell.json is not valid JSON"
  python3 -I -c 'import tomllib,sys; tomllib.load(open(sys.argv[1],"rb"))' "$ROOT/mise/.config/mise/config.toml" 2>/dev/null \
    && ok "mise config.toml is valid TOML" || bad "mise config.toml is not valid TOML"
fi
for h in commit-msg post-checkout post-commit post-merge pre-push; do
  [ -x "$ROOT/git-hooks/.git-hooks/$h" ] && ok "repo hook $h is executable" || bad "repo hook $h missing or not executable"
done
case " $(sed -n 's/^STOW_PACKAGES="\(.*\)"/\1/p' "$ROOT/install/20-dotfiles.sh") " in
  *" git-hooks "*) ok "git-hooks is in STOW_PACKAGES" ;;
  *) bad "git-hooks missing from STOW_PACKAGES" ;;
esac

# --- sandbox: temp HOME + temp copy of the packages --------------------------------------------
export HOME=$T/home XDG_CONFIG_HOME=$T/home/.config XDG_STATE_HOME=$T/home/.local/state
export GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
unset GIT_CONFIG_GLOBAL GIT_CONFIG GH_TOKEN GITHUB_TOKEN GH_CONFIG_DIR
mkdir -p "$HOME"
DOTFILES_ROOT=$T/dotfiles
mkdir -p "$DOTFILES_ROOT"
for p in mise omarchy git git-hooks; do cp -a "$ROOT/$p" "$DOTFILES_ROOT/$p"; done
git -C "$DOTFILES_ROOT" init -q 2>/dev/null   # a checkout, left dirty on purpose: install_dotfiles then skips `git pull`

# Pre-existing plain files, as on a host that was configured by hand (or Omarchy's first run).
mkdir -p "$HOME/.config/mise" "$HOME/.config/omarchy" "$HOME/.config/git" "$HOME/.git-hooks"
printf '[tools]\nnode = "20"\n' >"$HOME/.config/mise/config.toml"
printf '{"version":1}\n' >"$HOME/.config/omarchy/shell.json"
printf '#!/bin/sh\nexit 0\n' >"$HOME/.git-hooks/commit-msg"; chmod +x "$HOME/.git-hooks/commit-msg"
# Omarchy's stock config: a plain file with a competing identity and default branch.
printf '[user]\n\tname = Someone Else\n\temail = else@example.invalid\n[init]\n\tdefaultBranch = main\n' >"$HOME/.config/git/config"

export DOTFILES_ROOT
# shellcheck disable=SC1091
. "$ROOT/install/lib.sh"
# shellcheck disable=SC1091
. "$ROOT/install/20-dotfiles.sh"
# shellcheck disable=SC1091
. "$ROOT/install/25-git.sh"

STOW_PACKAGES="mise omarchy git-hooks"   # install_dotfiles exactly as the installer runs it, minus unrelated packages
( install_dotfiles ) >"$T/dotfiles.out" 2>&1 || { bad "install_dotfiles failed"; sed 's/^/    /' "$T/dotfiles.out" >&2; }
( install_git ) >"$T/git.out" 2>&1 || info "install_git returned non-zero (see identity checks below)"

# --- links, and the plain files that were in the way were backed up -----------------------------
for f in .config/mise/config.toml .config/omarchy/shell.json .config/git/dotfiles.gitconfig \
  .git-hooks/commit-msg .git-hooks/post-checkout .git-hooks/post-commit .git-hooks/post-merge .git-hooks/pre-push; do
  [ -L "$HOME/$f" ] && ok "link ~/$f" || bad "not a symlink: ~/$f"
done
[ -d "$HOME/.git-hooks" ] && [ ! -L "$HOME/.git-hooks" ] && ok "~/.git-hooks is a real dir (stow did not fold it)" || bad "~/.git-hooks folded into a symlink"
for f in .config/mise/config.toml .config/omarchy/shell.json .git-hooks/commit-msg; do
  b=$(ls "$HOME/$f".bak.* 2>/dev/null | head -n1)
  [ -n "$b" ] && [ ! -L "$b" ] && ok "pre-existing ~/$f backed up before stowing" || bad "no backup of pre-existing ~/$f"
done
b=$(ls "$HOME/.config/mise/config.toml".bak.* 2>/dev/null | head -n1)
[ -n "$b" ] && grep -q 'node = "20"' "$b" && ok "mise backup keeps the original content" || bad "mise backup content lost"
cmp -s "$HOME/.config/mise/config.toml" "$ROOT/mise/.config/mise/config.toml" && ok "stowed mise config == repo file" || bad "stowed mise config differs from repo"
cmp -s "$HOME/.config/omarchy/shell.json" "$ROOT/omarchy/.config/omarchy/shell.json" && ok "stowed shell.json == repo file" || bad "stowed shell.json differs from repo"

# --- git: hooks path, aliases, identity, hooks executable ---------------------------------------
cd / || exit 1
hp=$(git config --type=path --get core.hookspath 2>/dev/null || true)
[ "$hp" = "$HOME/.git-hooks" ] && ok "core.hookspath resolves to ~/.git-hooks" || bad "core.hookspath is '$hp', want $HOME/.git-hooks"
for a in co:checkout br:branch ci:commit st:status; do
  v=$(git config --get "alias.${a%%:*}" 2>/dev/null || true)
  [ "$v" = "${a#*:}" ] && ok "alias ${a%%:*} = ${a#*:}" || bad "alias ${a%%:*} is '$v'"
done
[ "$(git config --get init.defaultbranch)" = "master" ] && ok "init.defaultBranch=master (dotfiles beat the stock config)" || bad "init.defaultBranch not master"
for kv in diff.algorithm=histogram diff.colormoved=plain diff.mnemonicprefix=true branch.sort=-committerdate \
  tag.sort=-version:refname column.ui=auto commit.verbose=true rerere.enabled=true pull.rebase=true push.autosetupremote=true; do
  [ "$(git config --get "${kv%%=*}" 2>/dev/null)" = "${kv#*=}" ] && ok "git ${kv%%=*}" || bad "git ${kv%%=*} != ${kv#*=}"
done
[ "$(git config --get filter.lfs.required)" = "true" ] && [ -n "$(git config --get filter.lfs.process)" ] && ok "filter.lfs declared" || bad "filter.lfs missing"
want=$(git config --file "$ROOT/git/.config/git/dotfiles.gitconfig" --get user.email)
[ "$(git config --get user.email)" = "$want" ] && ok "effective user.email is the dotfiles identity" || bad "effective user.email != $want"
if ( git_identity_check ) >/dev/null 2>&1; then ok "git_identity_check passes"; else bad "git_identity_check fails"; fi
for h in commit-msg post-checkout post-commit post-merge pre-push; do
  [ -x "$HOME/.git-hooks/$h" ] && ok "hook $h executable through the link" || bad "hook $h not executable"
done
grep -q 'hooks need git-lfs' "$T/git.out" && info "git_hooks_check warned: git-lfs not installed here" || ok "git_hooks_check: no warning (git-lfs present)"

# --- the hooks do their job -----------------------------------------------------------------------
R=$T/repo; git init -q "$R" && cd "$R" || exit 1
printf 'x\n' >f; git add f
git commit -q -m "feat: x" >/dev/null 2>&1 || true
git -c core.hooksPath=/dev/null commit -q --allow-empty -m "ctl" -m "Co-authored-by: Cursor <cursoragent@cursor.com>" >/dev/null 2>&1
git log -1 --format=%B 2>/dev/null | grep -qi 'cursoragent' && ok "control: without the hook the trailer survives" || bad "control commit lost the trailer without the hook (test is vacuous)"
git commit -q --allow-empty -m "feat: y" -m "Co-authored-by: Cursor <cursoragent@cursor.com>" >/dev/null 2>&1 || true
if git log -1 --format=%B 2>/dev/null | grep -qi 'cursoragent'; then bad "commit-msg hook did not strip the Cursor trailer"; else ok "commit-msg hook strips the Cursor trailer"; fi

# --- a machine WITHOUT git-lfs: plain git must keep working ---------------------------------------
NB=$T/nolfs-bin; mkdir -p "$NB"
for c in git sh bash env mktemp grep mv rm cat sed date dirname basename uname cut tr sort head mkdir ls cp; do
  p=$(command -v "$c" 2>/dev/null) && [ -n "$p" ] && ln -sf "$p" "$NB/$c"
done
git_nolfs() { PATH=$NB git "$@"; }
if PATH=$NB command -v git-lfs >/dev/null 2>&1; then
  info "git-lfs reachable via the minimal PATH; skipping the no-lfs checks"
else
  N=$T/plain; git_nolfs init -q "$N"; cd "$N" || exit 1
  printf 'a\n' >a
  git_nolfs status >/dev/null 2>&1 && ok "no git-lfs: git status works in a plain repo" || bad "no git-lfs: git status broke in a plain repo"
  git_nolfs add a >/dev/null 2>&1 && ok "no git-lfs: git add works in a plain repo" || bad "no git-lfs: git add broke in a plain repo"
  printf '*.bin filter=lfs diff=lfs merge=lfs -text\n' >.gitattributes; printf 'b\n' >b.bin
  git_nolfs status >/dev/null 2>&1 && ok "no git-lfs: git status works even with an lfs-attributed file present" \
    || bad "no git-lfs: git status broke in an lfs-attributed repo"
  git_nolfs add b.bin >/dev/null 2>&1 \
    && info "no git-lfs: git add of an lfs file succeeded" \
    || info "no git-lfs: only git add/checkout of files that .gitattributes routes to filter=lfs fails (filter.lfs.required=true, as on the host)"
  ( PATH=$NB; git_hooks_check ) 2>&1 | grep -q 'need git-lfs' \
    && ok "no git-lfs: git_hooks_check warns" || bad "no git-lfs: git_hooks_check stayed silent"
fi

exit "$fail"

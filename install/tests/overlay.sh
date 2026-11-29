#!/bin/sh
# Regression for the private overlay (${XDG_CONFIG_HOME:-~/.config}/dotfiles/private): install/92-repos.sh appends its
# repos.tsv rows (REPOS_FILE replaces both), install/67-gcloud.sh and gcp-scripts' gcloud-use.sh read its
# gcloud-accounts.tsv, the bash aliases generate one gcloud-<config> alias per row, and everything works without it.
# Temp HOME/XDG dirs, local git repos (file paths) and stub gcloud/kubectl only: no network, no real gcloud config.
# Usage: ./install/tests/overlay.sh   (skips cleanly without git or bash)
set -u
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}
fail=0
ok() { printf 'ok  - %s\n' "$*"; }
bad() { printf 'FAIL- %s\n' "$*" >&2; fail=1; }
command -v git >/dev/null 2>&1 || { printf 'skip- git not installed\n'; exit 0; }
command -v bash >/dev/null 2>&1 || { printf 'skip- bash not installed\n'; exit 0; }
T=$(mktemp -d "${TMPDIR:-/tmp}/overlay-test.XXXXXX"); trap 'rm -rf "$T"' EXIT INT TERM
export HOME=$T/home XDG_CONFIG_HOME=$T/xdg
unset REPOS_FILE REPOS_CLASSES DOTFILES_DIR GOOGLE_CLOUD_PROJECT GOOGLE_APPLICATION_CREDENTIALS 2>/dev/null || true
PV=$XDG_CONFIG_HOME/dotfiles/private
mkdir -p "$HOME" "$T/inst" "$T/stub"
TAB=$(printf '\t')

# ---- stubs: gcloud logs every call; `auth print-access-token` fails while $T/noauth exists ----------------------------
cat >"$T/stub/gcloud" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >>"$T/gcloud.calls"
case "\$*" in
  'auth print-access-token') [ ! -e "$T/noauth" ] ;;
  'auth login '*) rm -f "$T/noauth" ;;
  'config configurations describe '*) exit 1 ;;
  'config configurations activate nope') exit 1 ;;
  'config list '*) echo 'acct proj' ;;
esac
EOF
printf '#!/bin/sh\necho "kubectl $*" >>"%s/gcloud.calls"\necho ctx-stub\n' "$T" >"$T/stub/kubectl"
chmod +x "$T/stub/gcloud" "$T/stub/kubectl"
PATH=$T/stub:$PATH; export PATH

# ---- 1. repos: tracked rows + overlay rows, REPOS_FILE replaces both ----------------------------------------------------
for r in own work fork; do
  git init -q "$T/src-$r" && git -C "$T/src-$r" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
done
printf '# tracked\nWorks/own-repo\t%s\town\n' "$T/src-own" >"$T/inst/repos.tsv"
mkdir -p "$PV"
# overlay without a final newline, plus a comment: both must be harmless
printf '# overlay\nWorks/client/app\t%s\twork\nWorks/OSS/fork\t%s\tfork' "$T/src-work" "$T/src-fork" >"$PV/repos.tsv"
repos_sh() { INSTALL_DIR=$T/inst sh -c '. "$1/install/lib.sh"; . "$1/install/92-repos.sh"; shift; "$@"' sh "$ROOT" "$@"; }
if repos_sh install_repos >"$T/repos.out" 2>&1 && [ -d "$HOME/Works/own-repo/.git" ] && [ -d "$HOME/Works/client/app/.git" ] \
   && [ ! -e "$HOME/Works/OSS/fork" ]; then
  ok "repos clones tracked + overlay work/own rows (fork left to repos-extra)"
else bad "repos with an overlay: $(tr '\n' '|' <"$T/repos.out")"; fi
[ "$(repos_sh repos_third_party_paths)" = Works/OSS/fork ] && ok "overlay fork/ref rows count as third-party paths" || bad "third-party paths miss the overlay row"
printf 'Works/only\t%s\town\n' "$T/src-own" >"$T/only.tsv"
_rows=$(REPOS_FILE=$T/only.tsv repos_sh _repos_rows | grep -v '^$')
[ "$_rows" = "Works/only${TAB}$T/src-own${TAB}own" ] && ok "REPOS_FILE replaces the tracked manifest and the overlay" || bad "REPOS_FILE rows: $_rows"
printf '\nWorks/client/broken\t%s/missing\twork\n' "$T" >>"$PV/repos.tsv"   # leading \n: the file has no final newline
repos_sh install_repos >"$T/repos2.out" 2>&1 && bad "a failed overlay clone must fail the module" || ok "a failed overlay clone fails the module (rc survives the row loop)"
mv "$PV/repos.tsv" "$T/repos.tsv.saved"
repos_sh install_repos >"$T/repos3.out" 2>&1 && ok "no overlay: repos runs on the tracked manifest alone" || bad "repos without an overlay failed"

# ---- 2. gcloud module: one config per row, '-' = empty, one login line per account ----------------------------------
printf '# config\taccount\tproject\tregion\tzone\tcluster\toptions\npersonal\tme@example.com\tmy-proj\t-\t-\t-\t-\n' >"$T/inst/gcloud-accounts.tsv"
printf '# overlay\nwork-a\twork@client.example\tproj-a\t-\tzone-a\tcluster-a\t-\nwork-b\twork@client.example\tproj-b\tregion-b\t-\t-\tadc\nbad name\tx@y\tp\t-\t-\t-\t-\n' >"$PV/gcloud-accounts.tsv"
: >"$T/gcloud.calls"
INSTALL_DIR=$T/inst FORCE=1 sh -c 'set -e; . "$1/install/lib.sh"; . "$1/install/67-gcloud.sh"; install_gcloud' sh "$ROOT" >"$T/gc.out" 2>&1; rc=$?
C=$T/gcloud.calls
if [ "$rc" -eq 0 ] && grep -qx 'config configurations create personal' "$C" && grep -qx 'config configurations create work-a' "$C" \
   && grep -qx 'config configurations create work-b' "$C" && ! grep -q 'create bad' "$C" \
   && grep -qx 'config set project proj-a' "$C" && grep -qx 'config set compute/zone zone-a' "$C" \
   && grep -qx 'config set compute/region region-b' "$C" && ! grep -qx 'config set compute/region -' "$C" && ! grep -qx 'config set compute/zone -' "$C" \
   && [ "$(grep 'configurations activate' "$C" | tail -n 1)" = 'config configurations activate personal' ]; then
  ok "gcloud: configs from tracked + overlay rows, '-' columns skipped, odd names refused, personal left active"
else bad "gcloud module (rc=$rc): $(tr '\n' '|' <"$C" | cut -c1-400)"; fi
[ "$(grep -c 'gcloud auth login work@client.example' "$T/gc.out")" = 1 ] && grep -q 'gcloud auth login me@example.com' "$T/gc.out" \
  && ok "gcloud: the login checklist names each account once" || bad "login checklist: $(tr '\n' '|' <"$T/gc.out")"
printf '# only comments\n' >"$PV/gcloud-accounts.tsv"
INSTALL_DIR=$T/inst FORCE=1 sh -c 'set -e; . "$1/install/lib.sh"; . "$1/install/67-gcloud.sh"; install_gcloud' sh "$ROOT" >/dev/null 2>&1 \
  && ok "gcloud: a comments-only overlay table is harmless under set -e" || bad "gcloud failed on a comments-only overlay table"
printf 'work-a\twork@client.example\tproj-a\t-\tzone-a\tcluster-a\t-\nwork-b\twork@client.example\tproj-b\tregion-b\t-\t-\tadc\n' >"$PV/gcloud-accounts.tsv"

# ---- 3. gcloud-use.sh (sourced) + generated aliases ------------------------------------------------------------------
mkdir -p "$T/dot/install"; cp "$T/inst/gcloud-accounts.tsv" "$T/dot/install/"
GU=$ROOT/gcp-scripts/.local/bin/gcp/gcloud-use.sh
gu() { DOTFILES_DIR=$T/dot bash -c "$1" _ "$GU" >"$T/gu.out" 2>&1; }
: >"$C"; : >"$T/noauth"
if gu 'set -e; . "$1" work-a; [ "${-#*e}" != "$-" ] || exit 9' && grep -qx 'config configurations activate work-a' "$C" \
   && grep -qx 'auth login work@client.example' "$C" && grep -qx 'container clusters get-credentials cluster-a --zone=zone-a' "$C" \
   && grep -qx 'config set project proj-a' "$C"; then
  ok "gcloud-use: cluster row re-logs in on a failed probe, fetches credentials by zone, keeps errexit"
else bad "gcloud-use cluster row: $(tr '\n' '|' <"$C") / $(tr '\n' '|' <"$T/gu.out")"; fi
: >"$C"
if gu '. "$1" work-b; [ "$GOOGLE_CLOUD_PROJECT" = proj-b ] && [ -n "$GOOGLE_APPLICATION_CREDENTIALS" ]' \
   && grep -qx 'auth application-default set-quota-project proj-b' "$C" && ! grep -q 'get-credentials' "$C" && ! grep -q 'auth login' "$C"; then
  ok "gcloud-use: adc row sets the quota project and exports GOOGLE_CLOUD_PROJECT"
else bad "gcloud-use adc row: $(tr '\n' '|' <"$C")"; fi
: >"$C"
gu '. "$1" personal' && grep -qx 'config set project my-proj' "$C" && [ "$(grep -c 'config set' "$C")" = 1 ] \
  && ok "gcloud-use: the tracked personal row works (only its project re-applied)" || bad "gcloud-use personal: $(tr '\n' '|' <"$C")"
gu '. "$1" nope' && bad "gcloud-use with a failing activate returned 0" || ok "gcloud-use returns non-zero when activate fails (shell survives)"
gu 'g=$1; set --; . "$g"'; [ $? -eq 2 ] && grep -q 'personal work-a work-b' "$T/gu.out" && ok "gcloud-use without a name prints usage and the configurations" || bad "gcloud-use usage: $(cat "$T/gu.out")"
_al=$(DOTFILES_DIR=$T/dot bash -c '. "$1/bash/.config/bash/aliases.sh" >/dev/null 2>&1; alias' _ "$ROOT" | grep -o 'gcloud-[a-z-]*=' | tr '\n' ' ')
[ "$_al" = 'gcloud-personal= gcloud-use= gcloud-work-a= gcloud-work-b= ' ] && ok "bash aliases: gcloud-use plus one gcloud-<config> per row" || bad "generated aliases: $_al"
mv "$PV" "$T/pv.moved"
_al=$(DOTFILES_DIR=$T/dot bash -c '. "$1/bash/.config/bash/aliases.sh" >/dev/null 2>&1; alias' _ "$ROOT" | grep -o 'gcloud-[a-z-]*=' | tr '\n' ' ')
[ "$_al" = 'gcloud-personal= gcloud-use= ' ] && ok "no overlay: only the tracked configuration gets an alias" || bad "aliases without overlay: $_al"

[ "$fail" -eq 0 ] || exit 1

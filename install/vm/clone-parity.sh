#!/bin/sh
# Clone parity: does a restored guest (the golden VM after the one-liner) match the host it was cloned from?
# Builds a manifest of NAMES / COUNTS / SIZES on both machines (never file contents, rows or secret values) and diffs them.
#
#   install/vm/clone-parity.sh [outdir]                 host vs guest (guest from PARITY_GUEST=user@ip, else virsh domifaddr)
#   install/vm/clone-parity.sh --manifest               print this machine's manifest (what runs on both sides; ssh feeds it via `sh -s`)
#   install/vm/clone-parity.sh --compare HOST.mf GUEST.mf [outdir]
#
# Writes <outdir>/parity.txt (full table, default /tmp/clone-parity), prints it with at most PARITY_MAX_LINES (25)
# detail lines per section, exits 1 on any FAIL.
#
# Sections (PARITY_SKIP="a b ..." skips any of them, on both machines):
#   a git repos under ~/Works ~/Projects (depth <= 6): remote, branch, .git, dirty count, unpushed count
#   b file list (path + size) under ~/Works ~/Projects ~/Documents, minus restic/.config/backup/excludes.txt, the private
#     overlay's bak-excludes.txt (when present) and .git
#   c names of .env files, ~/.tokens, ~/.ssh, ~/.cloudflared, ~/.config/dotfiles/private (the private overlay)
#   d stow links into ~/dotfiles under ~/.config, ~ and ~/.local/bin
#   e mise tools (`mise ls --current`)        f enabled systemd user units
#   g explicitly installed packages (pacman -Qqe)
#   h database names + table counts of the postgres18 / mysql97 containers (when running)
# By-design differences live in install/vm/parity-allow.txt ("<section> <glob>  # reason"); they print as ALLOW and never fail.
#
# Env: PARITY_SKIP, PARITY_MAX_LINES, PARITY_ALLOW (file), PARITY_GUEST, GOLDEN, VM_USER, PARITY_TIMEOUT (seconds per side, 1800)
#      PARITY_REPO_TIMEOUT (seconds per git command, 60).

TAB=$(printf '\t')
HERE=$(CDPATH= cd -P -- "$(dirname "$0")" 2>/dev/null && pwd)
SELF=$0

# ---------------------------------------------------------------- manifest (runs on host AND guest) ----
have() { command -v "$1" >/dev/null 2>&1; }
skipped() { case " ${PARITY_SKIP:-} " in *" $1 "*) return 0 ;; esac; return 1; }
emit() { # section key value  (tabs/newlines in names are flattened; empty value -> -)
  _v=$3; [ -n "$_v" ] || _v=-
  printf '%s\t%s\t%s\n' "$1" "$(printf '%s' "$2" | tr '\t\n' '??')" "$(printf '%s' "$_v" | tr '\t\n' '??')"
}
note_err() { emit "$1" "!ERR:$2" "$3"; } # section prefix message ("" prefix = whole section)
# bounded external call: timeout when present
bound() { _s=$1; shift; if have timeout; then timeout "$_s" "$@"; else "$@"; fi; }
# keys from stdin lines "rel<TAB>value" -> section lines
to_sec() { awk -F'\t' -v s="$1" '{ v=$2; if (v=="") v="-"; print s "\t" $1 "\t" v }'; }

# find(1) expression from restic's excludes.txt, then the private overlay's bak-excludes.txt when present (bak reads both,
# in that order): bare names -> -name, **/x -> -path */x, negations kept alive
build_excludes() {
  _ex=$(dirname "$SELF")/../../restic/.config/backup/excludes.txt
  [ -r "$_ex" ] || _ex=$HOME/dotfiles/restic/.config/backup/excludes.txt
  EXCL_FILE=$_ex
  [ -r "$_ex" ] || return 1
  _pex=${XDG_CONFIG_HOME:-$HOME/.config}/dotfiles/private/bak-excludes.txt
  NEG_EXPR='' POS_EXPR=''
  while IFS= read -r _l; do
    case $_l in ''|'#'*) continue ;; esac
    case $_l in
      '!'*) _p=${_l#!}; _p=${_p#\*\*/}; NEG_EXPR="$NEG_EXPR${NEG_EXPR:+ -o }-path */$_p -o -path */$_p/*" ;;
      '**/'*) _p=${_l#\*\*/}; POS_EXPR="$POS_EXPR${POS_EXPR:+ -o }-path */$_p" ;;
      */*) POS_EXPR="$POS_EXPR${POS_EXPR:+ -o }-path */${_l#/}" ;;
      *) POS_EXPR="$POS_EXPR${POS_EXPR:+ -o }-name $_l" ;;
    esac
  done <<EOF
$(cat "$_ex"; [ ! -r "$_pex" ] || cat "$_pex")
EOF
  # virtualenvs are dependency dirs too (.venv, .venv-workers, venv ...): regenerable, never the same bytes on a clone
  POS_EXPR="$POS_EXPR${POS_EXPR:+ -o }-name .venv* -o -name venv"
  return 0
}

# Remote URL without anything that could be a credential: userinfo, ?query / #fragment, and token-looking path segments.
scrub_url() {
  sed -e 's#^\([A-Za-z+.-]*://\)[^/]*@#\1#' -e 's#[?#].*$##' \
      -e 's#/\(gh[pousr]_\|github_pat_\|glpat-\|xox[a-z]-\|sk-\)[A-Za-z0-9_-]*#/***#g' \
      -e 's#/[A-Za-z0-9_]\{32,\}\(/\|$\)#/***\1#g'
}

sec_a() {
  _t=${PARITY_REPO_TIMEOUT:-60}; GIT_OPTIONAL_LOCKS=0; export GIT_OPTIONAL_LOCKS   # never write an index while only looking
  for _r in Works Projects; do
    [ -d "$HOME/$_r" ] || continue
    find "$HOME/$_r" -maxdepth 7 -name node_modules -prune -o -name .git -prune -print 2>/dev/null
  done | LC_ALL=C sort | while IFS= read -r _g; do
    _d=${_g%/.git}; _rel=${_d#"$HOME"/}
    _gi() { bound "$_t" git -C "$_d" "$@" 2>/dev/null </dev/null; }
    _rn=$(_gi remote | head -n 1); case " $(_gi remote | tr '\n' ' ')" in *" origin "*) _rn=origin ;; esac
    _url=-; _unp=-
    if [ -n "$_rn" ]; then
      _url=$(_gi config --get "remote.$_rn.url" | scrub_url); [ -n "$_url" ] || _url=-
      if _gi rev-parse --verify -q '@{u}' >/dev/null; then _unp=$(_gi rev-list --count '@{u}..HEAD')
      else _unp=$(_gi rev-list --count HEAD --not --remotes); fi
      [ -n "$_unp" ] || _unp=?
    fi
    _br=$(_gi symbolic-ref --short -q HEAD); [ -n "$_br" ] || _br=detached
    _dirty=$(_gi status --porcelain | wc -l | tr -d ' ')
    emit a "$_rel" "remote=$_url;branch=$_br;git=1;dirty=$_dirty;unpushed=$_unp"
  done
}

sec_b() {
  _roots=''
  for _r in Works Projects Documents; do [ -d "$HOME/$_r" ] && _roots="$_roots $_r"; done
  [ -n "$_roots" ] || { emit b '!ERR:' 'no Works/Projects/Documents dir'; return 0; }
  build_excludes || { emit b '!ERR:' 'excludes.txt not found; cannot mirror the backup excludes'; return 0; }
  set -f   # the expressions carry literal globs for find
  # shellcheck disable=SC2086
  if [ -n "$NEG_EXPR" ]; then
    (cd "$HOME" && find $_roots -name .git -prune -o ! \( $NEG_EXPR \) \( $POS_EXPR \) -prune -o -type f -printf '%p\tsize=%s;mtime=%T@\n' 2>/dev/null)
  else
    (cd "$HOME" && find $_roots -name .git -prune -o \( $POS_EXPR \) -prune -o -type f -printf '%p\tsize=%s;mtime=%T@\n' 2>/dev/null)
  fi | to_sec b
  set +f
}

sec_c() {
  { for _r in Works Projects; do
      [ -d "$HOME/$_r" ] && find "$HOME/$_r" -maxdepth 7 \( -name node_modules -o -name .git \) -prune -o -type f -name '.env*' -print 2>/dev/null
    done | while IFS= read -r _f; do emit c "env:${_f#"$HOME"/}" present; done
    [ -f "$HOME/.env" ] && emit c "env:.env" present
    for _p in ".tokens:tokens" ".ssh:ssh" ".cloudflared:cloudflared" ".config/dotfiles/private:private"; do
      _dir=$HOME/${_p%%:*}; _pre=${_p##*:}
      if [ -d "$_dir" ]; then ls -A "$_dir" 2>/dev/null | while IFS= read -r _n; do emit c "$_pre:$_n" present; done
      fi
    done; }
}

sec_d() {
  { [ -d "$HOME/.config" ] && find "$HOME/.config" -maxdepth 5 \( -name google-chrome -o -name chromium -o -name BraveSoftware -o -name vivaldi -o -name microsoft-edge -o -name Code -o -name Cursor -o -name Slack -o -name discord -o -name mozilla -o -name obsidian \) -prune -o -type l -print 2>/dev/null
    find "$HOME" -maxdepth 1 -type l -print 2>/dev/null
    [ -d "$HOME/.local/bin" ] && find "$HOME/.local/bin" -maxdepth 3 -type l -print 2>/dev/null; } |
  while IFS= read -r _l; do
    _t=$(readlink "$_l" 2>/dev/null) || continue
    case "/$_t" in */dotfiles/*) emit d "${_l#"$HOME"/}" "${_t#*dotfiles/}" ;; esac
  done
}

sec_e() {
  have mise || { note_err e '' 'mise not installed'; return 0; }
  NO_COLOR=1 mise ls --current --no-header 2>/dev/null </dev/null | sed 's/\x1b\[[0-9;]*m//g' |
    awk 'NF>=2 { v=$2; if (v=="(missing)") v="missing"; print $1 "\t" v }' | to_sec e
}

sec_f() {
  have systemctl || { note_err f '' 'systemctl not installed'; return 0; }
  [ -n "${XDG_RUNTIME_DIR:-}" ] || XDG_RUNTIME_DIR=/run/user/$(id -u); export XDG_RUNTIME_DIR
  if _o=$(systemctl --user list-unit-files --state=enabled --no-legend 2>/dev/null </dev/null) && [ -n "$_o" ]; then
    printf '%s\n' "$_o" | awk '{ print $1 "\tenabled" }' | to_sec f
  else
    # no user manager reachable (plain ssh, no linger): fall back to the enable symlinks
    find "$HOME/.config/systemd/user" -mindepth 2 -maxdepth 2 -path '*.wants/*' 2>/dev/null | awk -F/ '{ print $NF "\tenabled" }' | to_sec f
  fi
}

sec_g() {
  have pacman || { note_err g '' 'pacman not installed'; return 0; }
  pacman -Qqe 2>/dev/null </dev/null | awk '{ print $1 "\tinstalled" }' | to_sec g
  # every installed package (explicit or dependency): lets the compare tell "present as a dependency" from "absent"
  pacman -Qq 2>/dev/null </dev/null | awk '{ print $1 "\t1" }' | to_sec q
}

DOCKER=
docker_pick() {
  have docker || return 1
  if docker info >/dev/null 2>&1 </dev/null; then DOCKER=docker
  elif have sudo && sudo -n true 2>/dev/null; then DOCKER='sudo -n docker'; else return 1; fi
}
dk() { $DOCKER "$@"; }
sec_h() {
  docker_pick || { note_err h '' 'docker not usable'; return 0; }
  _run=$(dk ps --format '{{.Names}}' 2>/dev/null </dev/null)
  if printf '%s\n' "$_run" | grep -qx postgres18; then
    _sq='select count(*) from information_schema.tables where table_schema not in ('"'"'pg_catalog'"'"','"'"'information_schema'"'"')'
    dk exec postgres18 sh -c 'psql -U "${POSTGRES_USER:-postgres}" -d postgres -Atc "select datname from pg_database where not datistemplate order by 1"' 2>/dev/null </dev/null |
    while IFS= read -r _db; do
      [ -n "$_db" ] || continue
      _n=$(dk exec postgres18 sh -c 'psql -U "${POSTGRES_USER:-postgres}" -d "$1" -Atc "$2"' _ "$_db" "$_sq" 2>/dev/null </dev/null)
      emit h "pg:$_db" "tables=${_n:-?}"
    done
  else note_err h pg 'postgres18 not running'; fi
  if printf '%s\n' "$_run" | grep -qx mysql97; then
    _mq="select s.schema_name, count(t.table_name) from information_schema.schemata s left join information_schema.tables t on t.table_schema=s.schema_name where s.schema_name not in ('mysql','sys','information_schema','performance_schema') group by s.schema_name order by 1"
    # the root password stays inside the container (env var there), never in our argv or output
    dk exec mysql97 sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot -N -B -e "$1"' _ "$_mq" 2>/dev/null </dev/null |
    while IFS="$TAB" read -r _db _n; do [ -n "$_db" ] && emit h "my:$_db" "tables=${_n:-?}"; done
  else note_err h my 'mysql97 not running'; fi
}

# Time of the newest local `works` snapshot (host only; the guest has no local repo). Local filesystem repo, read-only
# (--no-lock), never the remote. Files newer than this cannot be on a clone restored from it.
works_epoch() {
  have restic || return 0
  _repo=${BAK_LOCAL_REPO:-${BAK_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/bak}/local}; _pw=${BAK_TOKENS_DIR:-$HOME/.tokens}/.restic_password
  [ -d "$_repo" ] && [ -r "$_pw" ] || return 0
  _j=$(RESTIC_REPOSITORY=$_repo RESTIC_PASSWORD_FILE=$_pw restic snapshots --no-lock --tag works --latest 1 --json 2>/dev/null </dev/null)
  _t=$(printf '%s' "$_j" | sed -n 's/.*"time":"\([^"]*\)".*/\1/p' | head -n 1)
  [ -n "$_t" ] && date -d "$_t" +%s 2>/dev/null
  return 0
}

manifest() {
  exec </dev/null   # when fed by `sh -s`, the script itself is stdin: nothing below may read it
  if ! { skipped a && skipped b; }; then _we=$(works_epoch); [ -z "$_we" ] || emit m works_epoch "$_we"; fi
  emit m user "$(id -un)"; emit m home "$HOME"; emit m at "$(date -u +%FT%TZ)"
  for _s in a b c d e f g h; do
    skipped "$_s" && continue
    "sec_$_s" || note_err "$_s" '' "section failed (rc=$?)"
  done
  emit m end 1
}

# ---------------------------------------------------------------- compare (host side only) ----
SEC_NAMES='a|git repos
b|file lists
c|secret/env names
d|stow links
e|mise tools
f|user units
g|packages
h|databases'

# stdin: key<TAB>hostval<TAB>guestval (joined, @@NONE@@ = absent). Emits TOTAL then LEVEL<TAB>key<TAB>reason.
cmp_awk() { # $1 section, $2 allow file, $3 works snapshot epoch (0 = unknown), $4 file with the guest's installed packages (section g)
  awk -F'\t' -v sec="$1" -v allow="$2" -v wepoch="${3:-0}" -v qfile="${4:-/dev/null}" '
  function glob2re(g,   i,c,r) { r="^"; for (i=1;i<=length(g);i++) { c=substr(g,i,1)
      if (c=="*") r=r ".*"; else if (c=="?") r=r "."; else if (index("\\.^$+(){}|[]",c)) r=r "\\" c; else r=r c } return r "$" }
  function allowed(k,   i) { for (i=1;i<=na;i++) if (k ~ re[i]) return 1; return 0 }
  function out(l,k,r) { if (l!="PASS" && allowed(k)) l="ALLOW"; print l "\t" k "\t" r }
  function skipkey(k,   p) { for (p in herr) if (p=="" || index(k,p ":")==1) return 1; for (p in gerr) if (p=="" || index(k,p ":")==1) return 1; return 0 }
  function bsize(s) { return (index(s,"size=")==1) ? field(s,"size") : s }          # b rows: "size=N;mtime=E" (older manifests: just N)
  function bmtime(s) { return (index(s,"size=")==1) ? field(s,"mtime")+0 : 0 }
  function newer(s) { return (wepoch+0 > 0 && bmtime(s) > wepoch+0) }
  function venv(k) { return (k ~ /(^|\/)\.venv[^\/]*(\/|$)/ || k ~ /(^|\/)venv(\/|$)/) }
  function field(s,name,   n,a,i) { n=split(s,a,";"); for (i=1;i<=n;i++) if (index(a[i],name "=")==1) return substr(a[i],length(name)+2); return "?" }
  BEGIN { N="@@NONE@@"
    while ((getline q < qfile) > 0) { split(q,qa,"\t"); Q[qa[1]]=1; nq++ }
    while ((getline l < allow) > 0) { sub(/[ \t]*#.*/,"",l); if (l ~ /^[ \t]*$/) continue; split(l,p,/[ \t]+/); if (p[1]==sec) re[++na]=glob2re(p[2]) } }
  { n++; K[n]=$1; H[n]=$2; G[n]=$3 }
  END {
    for (i=1;i<=n;i++) if (K[i] ~ /^!ERR:/) { pf=substr(K[i],6); if (H[i]!=N) herr[pf]=H[i]; if (G[i]!=N) gerr[pf]=G[i] }
    tot=0; for (i=1;i<=n;i++) if (K[i] !~ /^!ERR:/ && !skipkey(K[i]) && !(sec=="b" && venv(K[i]))) tot++
    print "TOTAL\t" tot "\t"
    for (p in herr) print "WARN\t(probe)\ton host: " herr[p]
    for (p in gerr) print "WARN\t(probe)\ton guest: " gerr[p]
    for (i=1;i<=n;i++) { k=K[i]; h=H[i]; g=G[i]
      if (k ~ /^!ERR:/ || skipkey(k)) continue
      if (sec=="b" && venv(k)) continue
      if (h==N) { out("WARN",k,(sec=="a"?"extra repo only on guest":"only on guest")); continue }
      if (g==N) {
        if (sec=="g" && (k in Q)) out("WARN",k,"present as a dependency on the guest (installed, not explicitly)")
        else if (sec=="g" && nq==0) out("FAIL",k,"missing on guest (guest manifest has no installed-package list, so dependencies cannot be told apart)")
        else if (sec=="b" && newer(h)) out("WARN",k,"newer than the last works backup (host mtime after the snapshot)")
        else out("FAIL",k,(sec=="a"?"repo missing on guest (dir not restored, or no .git)":(sec=="d"?"stow link missing on guest":"missing on guest")))
        continue }
      if (sec=="b") { if (bsize(h)==bsize(g)) continue
        if (newer(h)) out("WARN",k,"changed after the last works backup (size host=" bsize(h) " guest=" bsize(g) ")")
        else out("FAIL",k,"size differs (host=" bsize(h) " guest=" bsize(g) " bytes)")
        continue }
      if (h==g) { if (sec=="a" && field(h,"remote")=="-") out("WARN",k,"no remote configured (unpushed cannot be verified)"); continue }
      if (sec=="a") { split("remote branch git dirty unpushed",F," ")
        for (j=1;j<=5;j++) { a=field(h,F[j]); b=field(g,F[j])
          if (a!=b) { if (F[j]=="dirty") out("WARN",k,"dirty differs (host=" a " guest=" b "): working-tree changes made after the last works backup are expected")
                      else out("FAIL",k,F[j] " differs (host=" a " guest=" b ")") } } }
      else if (sec=="d") out("FAIL",k,"link target differs (host=" h " guest=" g ")")
      else if (sec=="e") out("WARN",k,"version differs (host=" h " guest=" g ")")
      else if (sec=="h") out("FAIL",k,"table count differs (host " h ", guest " g ")")
      else out("FAIL",k,"differs (host=" h " guest=" g ")")
    }
  }'
}

section_of() { awk -F'\t' -v s="$2" '$1==s { print $2 "\t" $3 }' "$1" | LC_ALL=C sort -t "$TAB" -k1,1; }

compare() { # host.mf guest.mf outdir
  _hm=$1; _gm=$2; _out=$3; mkdir -p "$_out" || return 2
  _allow=${PARITY_ALLOW:-$HERE/parity-allow.txt}; [ -r "$_allow" ] || _allow=/dev/null
  _max=${PARITY_MAX_LINES:-25}
  _w=$(mktemp -d "${TMPDIR:-/tmp}/parity.XXXXXX") || return 2
  _rep=$_out/parity.txt; : >"$_rep"
  _nfail=0; _nwarn=0
  _we=$(awk -F'\t' '$1=="m"&&$2=="works_epoch"{print $3; exit}' "$_hm"); _we=${_we:-0}
  : >"$_w/screen"
  p() { printf '%s\n' "$*" >>"$_rep"; printf '%s\n' "$*" >>"$_w/screen"; }
  # manifests must be complete, or every "missing" below would be noise
  for _side in host guest; do
    if [ "$_side" = host ]; then _f=$_hm; else _f=$_gm; fi
    if ! grep -q "^m${TAB}end${TAB}1\$" "$_f" 2>/dev/null; then
      p "FAIL  -  manifest      $_side manifest missing or incomplete ($_f)"; _nfail=$((_nfail + 1))
    fi
  done
  p "parity  host=$(awk -F'\t' '$1=="m"&&$2=="home"{print $3}' "$_hm")  guest=$(awk -F'\t' '$1=="m"&&$2=="home"{print $3}' "$_gm")  at=$(date -u +%FT%TZ)"
  p "paths are compared relative to each HOME; allow list: ${_allow}"
  if [ "$_we" -gt 0 ] 2>/dev/null; then p "last local works backup: $(date -d "@$_we" '+%F %T') (host files newer than this are WARN, not FAIL)"; else p "last local works backup: unknown (no mtime tolerance for files)"; fi
  printf '%s\n' "$SEC_NAMES" >"$_w/names"
  while IFS='|' read -r _s _n; do
    if skipped "$_s"; then p "SKIP  $_s  $_n  (PARITY_SKIP)"; continue; fi
    section_of "$_hm" "$_s" >"$_w/h"; section_of "$_gm" "$_s" >"$_w/g"
    section_of "$_gm" q >"$_w/q"
    LC_ALL=C join -t "$TAB" -a1 -a2 -e '@@NONE@@' -o 0,1.2,2.2 "$_w/h" "$_w/g" | cmp_awk "$_s" "$_allow" "$_we" "$_w/q" >"$_w/res"
    _tot=$(awk -F'\t' '$1=="TOTAL"{print $2}' "$_w/res")
    _f=$(grep -c '^FAIL	' "$_w/res"); _wn=$(grep -c '^WARN	' "$_w/res"); _al=$(grep -c '^ALLOW	' "$_w/res")
    if [ "$_f" -gt 0 ]; then _st=FAIL; elif [ "$_wn" -gt 0 ]; then _st=WARN; else _st=PASS; fi
    _nfail=$((_nfail + _f)); _nwarn=$((_nwarn + _wn))
    p "$_st  $_s  $_n  compared=${_tot:-0} fail=$_f warn=$_wn allowed=$_al"
    grep -v '^TOTAL	' "$_w/res" | awk -F'\t' '{ printf "      %-5s %s: %s\n", $1, $2, $3 }' >"$_w/det"
    cat "$_w/det" >>"$_rep"
    head -n "$_max" "$_w/det" >>"$_w/screen"
    _more=$(( $(wc -l <"$_w/det") - _max )); [ "$_more" -gt 0 ] && printf '      ... %s more (all in %s)\n' "$_more" "$_rep" >>"$_w/screen"
  done <"$_w/names"
  if [ "$_nfail" -gt 0 ]; then _res="RESULT=FAIL fail=$_nfail warn=$_nwarn"; else _res="RESULT=PASS fail=0 warn=$_nwarn"; fi
  p "$_res"
  cat "$_w/screen"
  rm -rf "$_w"
  [ "$_nfail" -eq 0 ]
}

# ---------------------------------------------------------------- live run: host + guest ----
live() { # outdir
  _out=$1; mkdir -p "$_out" || exit 2
  _g=${PARITY_GUEST:-}
  if [ -z "$_g" ]; then
    _vm=${GOLDEN:-omarchy-golden}
    _ip=$(virsh -c qemu:///system domifaddr "$_vm" 2>/dev/null | awk '/ipv4/{sub("/.*","",$4);print $4;exit}')
    [ -n "$_ip" ] || { echo "clone-parity: no guest (set PARITY_GUEST=user@ip or start $_vm)" >&2; exit 2; }
    _g=${VM_USER:-tester}@$_ip
  fi
  _to=${PARITY_TIMEOUT:-1800}
  # the skip list is a plain word list; refuse anything else before it goes into a remote command line
  case "${PARITY_SKIP:-}" in *[!a-h\ ]*) echo "clone-parity: PARITY_SKIP must be letters a-h separated by spaces" >&2; exit 2 ;; esac
  # never compare a stale or partial manifest: old files go first, and a failed generator fails the run
  rm -f "$_out/host.manifest" "$_out/guest.manifest" "$_out/host.manifest.err" "$_out/guest.manifest.err" "$_out/parity.txt"
  echo "parity: building the manifests (host and $_g in parallel)"
  sh "$SELF" --manifest >"$_out/host.manifest" 2>"$_out/host.manifest.err" &
  _hp=$!
  bound "$_to" ssh -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o BatchMode=yes -o LogLevel=ERROR -o ConnectTimeout=10 "$_g" \
    "PARITY_SKIP='${PARITY_SKIP:-}' PARITY_REPO_TIMEOUT='${PARITY_REPO_TIMEOUT:-60}' sh -s -- --manifest" <"$SELF" >"$_out/guest.manifest" 2>"$_out/guest.manifest.err" &
  _gp=$!
  _hrc=0; _grc=0
  wait "$_hp" || _hrc=$?
  wait "$_gp" || _grc=$?
  if [ "$_hrc" -ne 0 ] || [ "$_grc" -ne 0 ]; then
    { [ "$_hrc" -eq 0 ] || echo "FAIL  -  manifest      host manifest generation failed (rc=$_hrc)"
      [ "$_grc" -eq 0 ] || echo "FAIL  -  manifest      guest manifest generation/ssh failed (rc=$_grc; $_out/guest.manifest.err)"
      echo "RESULT=FAIL fail=1 warn=0 (manifests not compared)"; } | tee "$_out/parity.txt"
    return 1
  fi
  compare "$_out/host.manifest" "$_out/guest.manifest" "$_out"
}

main() {
  case "${1:-}" in
    --manifest) manifest ;;
    --compare) [ $# -ge 3 ] || { echo "usage: $0 --compare HOST.mf GUEST.mf [outdir]" >&2; exit 2; }; compare "$2" "$3" "${4:-/tmp/clone-parity}" ;;
    -h|--help) sed -n '2,24p' "$SELF" ;;
    *) live "${1:-/tmp/clone-parity}" ;;
  esac
}
main "$@"

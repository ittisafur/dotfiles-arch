#!/bin/sh
# Coverage for bak's additional backup sets (databases, downloads, home), the agent-state paths of `learnings`
# (credential excludes, staged SQLite, mcpServers merge, npx-skills manifest) and the skills reinstall (install/89-agent-skills.sh).
# Everything is disposable: filesystem restic repos and a fake HOME/state under a temp dir, a stub `docker` that runs the very
# scripts bak sends into a container against fake psql/pg_dump/mysql/mysqldump, stub systemd-detect-virt/npx/notify-send/restic.
# No network, no real state, no real docker, no ~/.tokens. Usage: ./install/tests/coverage.sh   (skips cleanly without restic)
set -eu
ROOT=${DOTFILES_ROOT:-$(CDPATH= cd -P -- "$(dirname "$0")/../.." && pwd)}; BAK=$ROOT/bin/.local/bin/bak
ok(){ printf 'ok  - %s\n' "$*"; }; bad(){ printf 'FAIL- %s\n' "$*" >&2; exit 1; }
command -v restic >/dev/null 2>&1 || { printf 'skip- restic not installed\n'; exit 0; }
command -v python3 >/dev/null 2>&1 || { printf 'skip- python3 not installed\n'; exit 0; }
T=$(mktemp -d "${TMPDIR:-/tmp}/bak-coverage.XXXXXX"); trap 'rm -rf "$T"' EXIT INT TERM

# --- PATH: a farm of symlinks to the system tools WITHOUT docker / systemd-detect-virt / notify-send, plus stubs in front ---
FARM=$T/farm; STUB=$T/stub; FX=$T/fx; mkdir -p "$FARM" "$STUB" "$FX/bin" "$FX/c"
for d in /usr/bin /bin; do
  for f in "$d"/*; do
    n=${f##*/}; case $n in docker|sudo|systemd-detect-virt|notify-send|npx|mysql|mysqldump|mariadb|mariadb-dump|psql|pg_dump|pg_restore|createdb) continue ;; esac
    [ -e "$FARM/$n" ] || ln -s "$f" "$FARM/$n" 2>/dev/null || true
  done
done
REAL_RESTIC=$(command -v restic)
cat >"$STUB/systemd-detect-virt" <<'EOF'
#!/bin/sh
case ${FAKE_VIRT:-none} in none) exit 1 ;; *) [ "${1:-}" = --quiet ] || echo "$FAKE_VIRT"; exit 0 ;; esac
EOF
cat >"$STUB/notify-send" <<'EOF'
#!/bin/sh
echo "$*" >>"$FX/notify.log"
EOF
cat >"$STUB/restic" <<EOF
#!/bin/sh
case "\${1:-}" in forget) echo "\$*" >>"\$FX/forget.log" ;; esac
exec $REAL_RESTIC "\$@"
EOF
# stub docker: ps / inspect / exec [-i] CONTAINER CMD... ; the command runs with the container's env file and fake DB clients
cat >"$STUB/sudo" <<'EOF'
#!/bin/sh
# stub sudo: only `sudo -n docker ...`; $FX/nosudo makes it refuse (password needed). Runs the stub docker as "root".
[ "${1:-}" = -n ] && shift
echo "sudo $*" >>"$FX/sudo.log"
[ ! -f "$FX/nosudo" ] || { echo 'sudo: a password is required' >&2; exit 1; }
[ "${1:-}" = docker ] || exit 1
SUDO_STUB=1 exec "$@"
EOF
cat >"$STUB/docker" <<'EOF'
#!/bin/sh
echo "docker $*" >>"$FX/docker.log"
case ${1:-} in
  info) [ ! -f "$FX/docker-down" ] || exit 1
        [ ! -f "$FX/nogroup" ] || [ -n "${SUDO_STUB:-}" ] || { echo "plain $*" >>"$FX/denied.log"; echo 'permission denied (not in the docker group)' >&2; exit 1; }
        exit 0 ;;
  ps)
    [ ! -f "$FX/docker-down" ] || exit 1
    [ ! -f "$FX/nogroup" ] || [ -n "${SUDO_STUB:-}" ] || { echo "plain $*" >>"$FX/denied.log"; exit 1; }
    while IFS='|' read -r name image state; do
      [ "$state" = running ] || continue
      case "$*" in *Image*) printf '%s|%s\n' "$name" "$image" ;; *) printf '%s\n' "$name" ;; esac
    done <"$FX/containers" ;;
  inspect) exit 1 ;;
  exec)
    shift; [ "${1:-}" != -i ] || shift
    [ ! -f "$FX/nogroup" ] || [ -n "${SUDO_STUB:-}" ] || { echo "plain exec" >>"$FX/denied.log"; exit 1; }
    c=$1; shift
    grep -q "^$c|.*|running\$" "$FX/containers" || { echo "Error: container $c is not running" >&2; exit 1; }
    set -a; . "$FX/c/$c/env"; set +a
    CF=$FX/c/$c; export CF
    B=$FX/bin; [ ! -f "$CF/maria-only" ] || B=$FX/bin-maria
    PATH=$B:$PATH exec "$@" ;;
  *) exit 1 ;;
esac
EOF
cat >"$FX/bin/psql" <<'EOF'
#!/bin/sh
user=; db=; sql=
while [ $# -gt 0 ]; do case $1 in -U) user=$2; shift 2 ;; -d) db=$2; shift 2 ;; -c) sql=$2; shift 2 ;; *) shift ;; esac; done
[ -n "$user" ] || { echo 'psql: FATAL: role "root" does not exist' >&2; exit 2; }
[ "$user" = "${POSTGRES_USER:-postgres}" ] || { echo 'psql: FATAL: no such role' >&2; exit 2; }
[ ! -f "$CF/psql-broken" ] || { echo 'psql: connection refused' >&2; exit 2; }
case $sql in
  *"FROM pg_database WHERE datistemplate"*) ls "$CF/pg"; echo postgres; echo template0; echo template1 ;;
  *"FROM pg_database WHERE datname = "*) n=${sql##*= \'}; n=${n%\'}; if [ -d "$CF/pg/$n" ]; then echo 1; else echo 0; fi ;;
  *"FROM pg_class"*)
    [ -d "$CF/pg/$db" ] || exit 2
    [ ! -f "$CF/pg/$db/check-fails" ] || { echo 'psql: ERROR' >&2; exit 2; }
    if [ -f "$CF/pg/$db/garbage" ]; then echo "NOTICE: something"; else cat "$CF/pg/$db/tables"; fi ;;
  *) exit 3 ;;
esac
EOF
cat >"$FX/bin/pg_dump" <<'EOF'
#!/bin/sh
user=; fmt=; db=
while [ $# -gt 0 ]; do case $1 in -U) user=$2; shift 2 ;; -Fc) fmt=c; shift ;; *) db=$1; shift ;; esac; done
[ -n "$user" ] || { echo 'pg_dump: FATAL: role "root" does not exist' >&2; exit 1; }
[ "$fmt" = c ] && [ -d "$CF/pg/$db" ] || exit 1
if [ -f "$CF/pg/$db/dump-fails" ]; then printf 'PGDMP-HALF-WRITTEN'; exit 1; fi
printf 'PGDMP %s\n' "$db"; cat "$CF/pg/$db/data"
EOF
cat >"$FX/bin/pg_restore" <<'EOF'
#!/bin/sh
db=; while [ $# -gt 0 ]; do case $1 in -d) db=$2; shift 2 ;; *) shift ;; esac; done
[ -d "$CF/pg/$db" ] || exit 1
cat >"$CF/pg/$db/restored"; echo 1 >"$CF/pg/$db/tables"; echo "pg_restore $db" >>"$FX/loads.log"
EOF
cat >"$FX/bin/createdb" <<'EOF'
#!/bin/sh
db=; while [ $# -gt 0 ]; do case $1 in -U) shift 2 ;; *) db=$1; shift ;; esac; done
mkdir -p "$CF/pg/$db"; echo 0 >"$CF/pg/$db/tables"; echo "createdb $db" >>"$FX/loads.log"
EOF
cat >"$FX/bin/mysql" <<'EOF'
#!/bin/sh
e=; db=; hasq=0
for a in "$@"; do case $a in -p*) echo 'mysql: password on the command line' >&2; exit 9 ;; esac; done
[ "${MYSQL_PWD:-}" = "${MYSQL_ROOT_PASSWORD:-${MARIADB_ROOT_PASSWORD:-}}" ] || { echo 'ERROR 1045: Access denied' >&2; exit 1; }
while [ $# -gt 0 ]; do case $1 in -e) e=$2; hasq=1; shift 2 ;; -u*|-N|-B) shift ;; *) db=$1; shift ;; esac; done
if [ "$hasq" = 0 ]; then
  [ -d "$CF/my/$db" ] || exit 1
  cat >"$CF/my/$db/incoming.sql"
  [ ! -f "$CF/my/$db/load-fails" ] || { echo 'ERROR 1064 (42000): syntax error' >&2; exit 1; }
  # like a GTID server: a second SET @@GLOBAL.GTID_PURGED is rejected once one has been applied
  if grep -q '^SET @@GLOBAL.GTID_PURGED' "$CF/my/$db/incoming.sql"; then
    [ ! -f "$CF/gtid-applied" ] || { echo 'ERROR 3546 (HY000) at line 24: @@GLOBAL.GTID_PURGED cannot be changed: the added gtid set must not overlap with @@GLOBAL.GTID_EXECUTED' >&2; exit 1; }
    : >"$CF/gtid-applied"
  fi
  mv "$CF/my/$db/incoming.sql" "$CF/my/$db/loaded.sql"; echo 1 >"$CF/my/$db/tables"; echo "mysql-load $db" >>"$FX/loads.log"; exit 0
fi
[ ! -f "$CF/mysql-broken" ] || { echo 'ERROR 2002: cannot connect' >&2; exit 1; }
case $e in
  "SHOW DATABASES") ls "$CF/my"; printf 'information_schema\nmysql\nperformance_schema\nsys\n' ;;
  *"information_schema.schemata WHERE schema_name = "*) n=${e##*= \'}; n=${n%\'}; if [ -d "$CF/my/$n" ]; then echo 1; else echo 0; fi ;;
  *"information_schema.tables WHERE table_schema = "*) n=${e#*table_schema = \'}; n=${n%%\'*}; [ -d "$CF/my/$n" ] || exit 1; cat "$CF/my/$n/tables" ;;
  "CREATE DATABASE "*) n=${e#CREATE DATABASE \`}; n=${n%\`}; mkdir -p "$CF/my/$n"; echo 0 >"$CF/my/$n/tables"; echo "create-db $n" >>"$FX/loads.log" ;;
  *) exit 3 ;;
esac
EOF
cat >"$FX/bin/mysqldump" <<'EOF'
#!/bin/sh
echo "mysqldump $*" >>"$FX/dump.argv"
gtid=1
for a in "$@"; do case $a in --set-gtid-purged=OFF) gtid=0 ;; esac; done
for a in "$@"; do case $a in -p*) echo 'mysqldump: password on the command line' >&2; exit 9 ;; esac; done
[ "${MYSQL_PWD:-}" = "${MYSQL_ROOT_PASSWORD:-${MARIADB_ROOT_PASSWORD:-}}" ] || { echo 'ERROR 1045: Access denied' >&2; exit 2; }
for db; do :; done
[ -d "$CF/my/$db" ] || exit 2
if [ -f "$CF/my/$db/dump-fails" ]; then printf -- '-- half written'; exit 2; fi
printf -- '-- MYSQLDUMP %s\n' "$db"
[ "$gtid" = 0 ] || printf -- "SET @@GLOBAL.GTID_PURGED=/*!80000 '+'*/ 'aaaa-bbbb:1-2580';\n"
cat "$CF/my/$db/data"
EOF
# mariadb-dump: like the real one it has no --set-gtid-purged option
sed -e 's/^echo "mysqldump/echo "mariadb-dump/' -e 's/^gtid=1/for a in "$@"; do case $a in --set-gtid-purged*) echo "mariadb-dump: unknown option $a" >\&2; exit 7 ;; esac; done; gtid=0/' "$FX/bin/mysqldump" >"$FX/bin/mariadb-dump"
# a mariadb-style container image has no `mysqldump`: its PATH is bin-maria (everything but mysqldump)
mkdir -p "$FX/bin-maria"; chmod +x "$FX/bin"/*
for f in "$FX/bin"/*; do [ "${f##*/}" = mysqldump ] || ln -s "$f" "$FX/bin-maria/${f##*/}"; done
chmod +x "$STUB"/* "$FX/bin"/*
PATH_STUB=$STUB:$FARM          # docker + stubs
PATH_NODOCKER=$FARM            # no docker at all
: >"$FX/dump.argv"; : >"$FX/containers"; : >"$FX/sudo.log"; : >"$FX/denied.log"; : >"$FX/docker.log"; : >"$FX/loads.log"; : >"$FX/notify.log"; : >"$FX/forget.log"
export FX

fx_reset() { rm -rf "$FX/c"; mkdir -p "$FX/c"; : >"$FX/containers"; : >"$FX/loads.log"; }
fx_ct() { # name image state [KEY=VAL ...]
  _n=$1; _i=$2; _s=$3; shift 3
  printf '%s|%s|%s\n' "$_n" "$_i" "$_s" >>"$FX/containers"; mkdir -p "$FX/c/$_n/pg" "$FX/c/$_n/my"; : >"$FX/c/$_n/env"
  for _kv in "$@"; do printf '%s\n' "$_kv" >>"$FX/c/$_n/env"; done
}
fx_pg() { mkdir -p "$FX/c/$1/pg/$2"; printf '%s\n' "$3" >"$FX/c/$1/pg/$2/tables"; printf 'rows-of-%s\n' "$2" >"$FX/c/$1/pg/$2/data"; }   # container db tables
fx_my() { mkdir -p "$FX/c/$1/my/$2"; printf '%s\n' "$3" >"$FX/c/$1/my/$2/tables"; printf 'rows-of-%s\n' "$2" >"$FX/c/$1/my/$2/data"; }   # container db tables
PGPW=pg-secret-9f3a; MYPW=my-secret-71bc

# --- environment ---
# The fake HOME is a SHORT path (/tmp/<name>) with the state under it, like a real /home/<user>: `bak adopt` finds the old home through
# the marker at <home>/.local/state/bak/staging/meta/home, which it only trusts at that exact depth.
HR=$(mktemp -d /tmp/bakcov-home.XXXXXX); trap 'rm -rf "$T" "$HR"' EXIT INT TERM
export HOME=$HR XDG_CONFIG_HOME=$HR/.config XDG_STATE_HOME=$HR/.local/state BAK_STATE_DIR=$HR/.local/state/bak BAK_LOCAL_REPO=$T/repo BAK_TOKENS_DIR=$T/tokens BAK_ENV_FILE=/dev/null
export RESTIC_PASSWORD=test RESTIC_CACHE_DIR=$T/cache BAK_DOWNLOADS_INCLUDE=$ROOT/restic/.config/backup/downloads.include BAK_DOWNLOADS_MAX_FILE_MB=100
export BAK_EXCLUDES=$ROOT/restic/.config/backup/excludes.txt BAK_HINDSIGHT_CONTAINER=bak-test-none BAK_MEM0_SSH=none BAK_BROWSE=0 BAK_HOST=covhost
export BAK_WORKS_ROOTS=$HOME/Works BAK_WORKS_GIT_EXCLUDE=0 BAK_ADOPT_FG_DELAY=0 DOTFILES_ROOT=$ROOT
unset RESTIC_REPOSITORY RESTIC_PASSWORD_FILE BAK_RESTORE_HOST BAK_ADOPT_ALLOW_VM BACKUP_PUSH_IN_VM BAK_SOURCE BAK_OLD_HOME BAK_DB_IN_VM BAK_LEARN_PATHS 2>/dev/null || true
PATH=$PATH_STUB; export PATH
mkdir -p "$HOME/Downloads/code" "$HOME/Downloads/docs" "$HOME/.config/backup" "$HOME/.local/bin" "$HOME/Works" "$T/tokens"
# a copy of the shim alone would have no sibling bak-sh: install the bash implementation itself
cp "$ROOT/bin/.local/bin/bak-sh" "$HOME/.local/bin/bak"; chmod +x "$HOME/.local/bin/bak"

snap_ls() { RESTIC_REPOSITORY=$BAK_LOCAL_REPO restic --no-lock ls latest --tag "$1" --recursive 2>/dev/null || true; }   # tag -> one path per line
snap_json() { RESTIC_REPOSITORY=$BAK_LOCAL_REPO restic --no-lock snapshots --tag "$1" --json 2>/dev/null || true; }
has() { grep -q -- "$1" "$2"; }

# ============================ downloads ============================
printf doc >"$HOME/Downloads/a.pdf"; printf archive >"$HOME/Downloads/a.zip"; printf iso >"$HOME/Downloads/a.iso"; printf movie >"$HOME/Downloads/a.mp4"; printf code >"$HOME/Downloads/code/main.py"
"$BAK" downloads-candidates >"$T/candidates"
grep -q 'a.pdf' "$T/candidates" && grep -q 'code/main.py' "$T/candidates" || bad 'downloads include documents and code'
grep -Eq 'a.zip|a.iso|a.mp4' "$T/candidates" && bad 'downloads excludes archives, ISOs, and video' || ok 'downloads include and exclusions'
"$BAK" init >/dev/null 2>&1 || bad 'init'

# status of sets that never ran: named, with the no-snapshot text, and never a reason to flag the run stale on their own
"$BAK" status >"$T/status0" 2>&1 || true
for t in databases downloads home; do grep -q "^  $t: NO SNAPSHOT" "$T/status0" || bad "status lists $t with the no-snapshot text"; done
ok 'bak status lists databases/downloads/home with the no-snapshot text'

if "$BAK" run downloads >"$T/refuse" 2>&1; then bad 'downloads requires acceptance'; else grep -q 'not accepted' "$T/refuse" || bad 'acceptance refusal message'; fi
ok 'downloads refuses before acceptance'
"$BAK" downloads-accept >/dev/null; "$BAK" run downloads >/dev/null 2>&1 || bad 'accepted downloads run'
snap_ls downloads >"$T/dl.ls"
has '/Downloads/a.pdf$' "$T/dl.ls" && has '/Downloads/code/main.py$' "$T/dl.ls" || bad 'the accepted downloads run really backs up the candidates (snapshot lists them)'
grep -Eq 'a\.(zip|iso|mp4)' "$T/dl.ls" && bad 'downloads snapshot has an excluded type'
ok 'downloads accepted run: the snapshot holds exactly the candidates'
printf more >"$HOME/Downloads/new.txt"; if "$BAK" run downloads >"$T/changed" 2>&1; then bad 'changed list requires reaccept'; else grep -q 'not accepted' "$T/changed" || bad 'changed list refusal'; fi
ok 'changed downloads list requires reacceptance'
# restore: staged prefix stripped, existing files kept
mkdir -p "$T/dlhome"
( HOME=$T/dlhome BAK_STATE_DIR=$T/dlstate/bak XDG_STATE_HOME=$T/dlstate "$BAK" adopt downloads >/dev/null 2>&1 ) || bad 'adopt downloads'
[ -f "$T/dlhome/Downloads/a.pdf" ] && [ -f "$T/dlhome/Downloads/code/main.py" ] || bad 'adopt downloads puts the files back under ~/Downloads'
ok 'adopt downloads restores into ~/Downloads'

# ============================ credential excludes (real restic snapshots) ============================
H=$HOME
mkdir -p "$H/.codex/sessions/2026" "$H/.codex/rules" "$H/.hermes/sessions" "$H/.hermes/memories" "$H/.claude/projects/-home-u-auth-service" "$H/.claude/hooks" "$H/.claude/plans" "$H/.cursor/plans" "$H/Works/app/src/auth" "$H/Works/app/design"
for f in .codex/auth.json .codex/sessions/2026/oauth-token.json .codex/auth.lock .hermes/.env .hermes/auth.json .hermes/api-token .hermes/sessions/credentials.json \
         .claude/.credentials.json .claude/oauth_token .claude/hooks/auth-hook.sh .cursor/auth.json .cursor/plans/token-plan.md; do printf 'SECRET-VALUE\n' >"$H/$f"; done
for f in .codex/sessions/2026/s1.jsonl .codex/config.toml .codex/AGENTS.md .codex/history.jsonl .codex/rules/r.rules .hermes/sessions/x.jsonl .hermes/memories/m.md .hermes/SOUL.md .hermes/config.yaml \
         .claude/settings.json .claude/CLAUDE.md .claude/history.jsonl .claude/hooks/ok.sh .claude/plans/p.md .claude/projects/-home-u-auth-service/s.jsonl .cursor/plans/p.md .cursor/mcp.json; do printf 'ok-content\n' >"$H/$f"; done
printf 'a-note\n' >"$H/Works/app/notes.md"; printf 'login code\n' >"$H/Works/app/src/auth/login.ts"; printf ':root{}\n' >"$H/Works/app/design/tokens.css"; printf 'x\n' >"$H/Works/app/credentials-helper.py"
cat >"$H/.claude.json" <<'EOF'
{"numStartups": 3, "mcpServers": {"alpha": {"command": "a"}, "shared": {"command": "OLD"}}}
EOF
chmod 600 "$H/.claude.json"
# a live WAL-mode agent database + the npx-skills lock file
sqlite3 "$H/.hermes/state.db" "PRAGMA journal_mode=WAL; CREATE TABLE t(x); INSERT INTO t VALUES (1),(2),(3);" >/dev/null
mkdir -p "$XDG_STATE_HOME/skills"
cat >"$XDG_STATE_HOME/skills/.skill-lock.json" <<'EOF'
{"version": 3, "skills": {
 "wrangler": {"source": "cloudflare/skills", "sourceType": "github", "sourceUrl": "https://github.com/cloudflare/skills.git", "skillPath": "skills/wrangler/SKILL.md", "skillFolderHash": "h1", "installedAt": "x", "updatedAt": "x"},
 "workers-profiling": {"source": "cloudflare/skills", "sourceType": "github", "sourceUrl": "https://github.com/cloudflare/skills.git", "skillPath": "skills/workers-profiling/SKILL.md", "skillFolderHash": "h2", "installedAt": "x", "updatedAt": "x"},
 "frontend-design": {"source": "anthropics/skills", "sourceType": "github", "sourceUrl": "https://github.com/anthropics/skills.git", "skillPath": "skills/frontend-design/SKILL.md", "skillFolderHash": "h3", "installedAt": "x", "updatedAt": "x"}},
 "dismissed": {"findSkillsPrompt": true}, "lastSelectedAgents": ["claude-code", "codex"]}
EOF
# (1) the DEFAULT agent-state paths
"$BAK" run learnings >"$T/learn1.out" 2>&1 || { cat "$T/learn1.out" >&2; bad 'learnings run (default paths)'; }
snap_ls learnings >"$T/learn1.ls"
for f in .codex/auth.json .hermes/.env .claude/.credentials.json; do has "/$f\$" "$T/learn1.ls" && bad "credential file $f is in the learnings snapshot"; done
grep -Ei '(auth|token|credential)' "$T/learn1.ls" | grep -v 'auth-service' | grep -q . && bad 'a credential-like name is in the default learnings snapshot'
for f in .claude.json .claude/history.jsonl .claude/hooks/ok.sh .codex/config.toml .codex/AGENTS.md .codex/rules/r.rules .hermes/SOUL.md .hermes/config.yaml .cursor/mcp.json; do has "/$f\$" "$T/learn1.ls" || bad "agent state $f missing from the learnings snapshot"; done
ok 'learnings (default paths): agent state is in, credential files are not'
# (2) the excludes by themselves: whole agent dirs (and the credential files by name) as roots, so only the patterns keep them out
BAK_LEARN_PATHS="$H/.codex $H/.claude $H/.cursor $H/.claude.json $H/.hermes/sessions $H/.hermes/memories $H/.hermes/.env $H/.hermes/auth.json $H/.hermes/api-token $H/.hermes/config.yaml $H/.hermes/SOUL.md $H/.hermes/state.db" "$BAK" run learnings >"$T/learn2.out" 2>&1 || { cat "$T/learn2.out" >&2; bad 'learnings run (whole agent dirs)'; }
snap_ls learnings >"$T/learn2.ls"
for f in .codex/auth.json .codex/auth.lock .codex/sessions/2026/oauth-token.json .hermes/.env .hermes/auth.json .hermes/api-token .hermes/sessions/credentials.json \
         .claude/.credentials.json .claude/oauth_token .claude/hooks/auth-hook.sh .cursor/auth.json .cursor/plans/token-plan.md; do
  has "/$f\$" "$T/learn2.ls" && bad "credential file $f IS in a real restic snapshot of the fake HOME"
done
for f in .codex/sessions/2026/s1.jsonl .hermes/sessions/x.jsonl .hermes/config.yaml .claude/settings.json .claude/hooks/ok.sh .claude/projects/-home-u-auth-service/s.jsonl .cursor/plans/p.md; do has "/$f\$" "$T/learn2.ls" || bad "normal agent file $f lost to an exclude"; done
ok 'credential excludes: ~/.codex/auth.json, ~/.hermes/.env, ~/.claude/.credentials.json and any *auth*/*token*/*credential* under the agent homes are not in the snapshot'
# the excludes must not eat project code in the other sets; the private overlay's patterns apply after the tracked ones
mkdir -p "$H/Works/app/vendor-drop/custom" "$XDG_CONFIG_HOME/dotfiles/private"
printf 'x\n' >"$H/Works/app/vendor-drop/bundled.js"; printf 'x\n' >"$H/Works/app/vendor-drop/custom/c.php"
printf '%s\n' '# test overlay' '**/app/vendor-drop/*' '!**/app/vendor-drop/custom' >"$XDG_CONFIG_HOME/dotfiles/private/bak-excludes.txt"
BAK_WORKS_GIT_EXCLUDE=0 "$BAK" run works >"$T/works.out" 2>&1 || { cat "$T/works.out" >&2; bad 'works run'; }
rm -f "$XDG_CONFIG_HOME/dotfiles/private/bak-excludes.txt"
snap_ls works >"$T/works.ls"
for f in src/auth/login.ts design/tokens.css credentials-helper.py notes.md; do has "/Works/app/$f\$" "$T/works.ls" || bad "works snapshot lost $f (credential excludes must be scoped to the agent homes)"; done
ok 'credential excludes do not drop auth/token/credential source files from the works set'
if ! has '/Works/app/vendor-drop/bundled.js$' "$T/works.ls" && has '/Works/app/vendor-drop/custom/c.php$' "$T/works.ls"; then
  ok 'private overlay bak-excludes.txt: its pattern excludes and its negation re-includes'
else bad 'private overlay bak-excludes.txt not applied (or its negation lost)'; fi
# staged SQLite + skills manifest
has '/staging/agent-sqlite/.hermes/state.db$' "$T/learn1.ls" || bad 'consistent staged copy of hermes state.db is in the snapshot'
has "$H/.hermes/state.db\$" "$T/learn1.ls" && bad 'the raw live state.db is also backed up (torn copy risk)'
has '/staging/agent-skills/skills-manifest.json$' "$T/learn1.ls" || bad 'skills manifest is in the learnings snapshot'
ok 'learnings stages a consistent SQLite copy and the skills manifest'
# manifest content: only what `npx skills` recorded
RESTIC_REPOSITORY=$BAK_LOCAL_REPO restic --no-lock dump latest --tag learnings "$BAK_STATE_DIR/staging/agent-skills/skills-manifest.json" >"$T/manifest.json" 2>/dev/null || bad 'dump the manifest'
python3 -I - "$T/manifest.json" <<'PY' || bad 'manifest content'
import json, sys
m = json.load(open(sys.argv[1]))
assert m['agents'] == ['claude-code', 'codex'], m['agents']
assert [s['name'] for s in m['skills']] == ['frontend-design', 'workers-profiling', 'wrangler'], m['skills']
assert all(s['source'] in ('cloudflare/skills', 'anthropics/skills') and s['sourceType'] == 'github' for s in m['skills'])
assert not any('Hash' in k or 'At' in k for s in m['skills'] for k in s)
PY
ok 'skills manifest: names + source (+ agents), nothing else'

# ============================ mcpServers merge ============================
M=$T/mcp; mkdir -p "$M"
cat >"$M/restored.json" <<'EOF'
{"mcpServers": {"alpha": {"command": "RESTORED-alpha"}, "beta": {"command": "b"}, "shared": {"command": "RESTORED"}}, "other": 1}
EOF
cat >"$M/current.json" <<'EOF'
{"theme": "dark", "mcpServers": {"alpha": {"command": "CURRENT-alpha"}, "gamma": {"command": "g"}}}
EOF
chmod 600 "$M/current.json"; cp "$M/current.json" "$M/current.orig"
"$BAK" mcp-merge "$M/restored.json" "$M/current.json" >"$M/out" 2>&1 || bad 'mcp-merge rc'
python3 -I - "$M/current.json" <<'PY' || bad 'mcp merge result'
import json, sys
d = json.load(open(sys.argv[1])); s = d['mcpServers']
assert s['alpha']['command'] == 'CURRENT-alpha' and s['gamma']['command'] == 'g', s   # existing entries win and stay
assert s['beta']['command'] == 'b' and s['shared']['command'] == 'RESTORED', s          # missing ones are added
assert d['theme'] == 'dark' and 'other' not in d, d                                    # nothing else is touched or imported
PY
cmp -s "$M/current.orig" "$M/current.json.pre-merge" || bad '.pre-merge is a copy of the file as it was'
[ "$(stat -c %a "$M/current.json")" = 600 ] || bad 'the merged file keeps its mode'
ok 'mcpServers merge: existing kept, missing added, .pre-merge copy, mode kept'
cp "$M/current.json" "$M/after1"; "$BAK" mcp-merge "$M/restored.json" "$M/current.json" >/dev/null 2>&1; cmp -s "$M/after1" "$M/current.json" && [ "$(ls "$M" | grep -c 'current.json.pre-merge')" = 1 ] || bad 'mcp merge is idempotent (no change, no new copy)'
ok 'mcpServers merge: idempotent'
printf '{"mcpServers": {"delta": {"command": "d"}}}\n' >"$M/restored2.json"; "$BAK" mcp-merge "$M/restored2.json" "$M/current.json" >/dev/null 2>&1
cmp -s "$M/current.orig" "$M/current.json.pre-merge" && [ "$(ls "$M" | grep -c 'current.json.pre-merge')" = 2 ] || bad 'a later merge keeps the first .pre-merge and adds another copy'
ok 'mcpServers merge: an existing .pre-merge is never overwritten'
printf '{ this is not json' >"$M/bad.json"; cp "$M/bad.json" "$M/bad.orig"
"$BAK" mcp-merge "$M/restored.json" "$M/bad.json" >/dev/null 2>&1 || bad 'invalid current file must not fail the adopt'
cmp -s "$M/bad.orig" "$M/bad.json" && [ ! -e "$M/bad.json.pre-merge" ] || bad 'an invalid current file is left byte-for-byte untouched'
cp "$M/current.json" "$M/cur.orig"; "$BAK" mcp-merge "$M/bad.json" "$M/current.json" >/dev/null 2>&1 || bad 'invalid restored file must not fail the adopt'
cmp -s "$M/cur.orig" "$M/current.json" || bad 'an invalid RESTORED file must not damage the current file'
ok 'mcpServers merge: invalid JSON on either side leaves the current file untouched'
"$BAK" mcp-merge "$M/restored.json" "$M/none.json" >/dev/null 2>&1 && python3 -I -c "import json,sys; assert 'beta' in json.load(open('$M/none.json'))['mcpServers']" || bad 'missing current file gets the restored copy'
ok 'mcpServers merge: missing current file'

# end to end: bak adopt learnings into a fresh HOME that already has its own ~/.claude.json (the tar merge keeps it, mcpServers are merged)
N=$T/newhome; mkdir -p "$N/.hermes"
printf '{"numStartups": 99, "mcpServers": {"gamma": {"command": "NEW-gamma"}, "shared": {"command": "NEWER"}}}\n' >"$N/.claude.json"; chmod 600 "$N/.claude.json"
( HOME=$N BAK_STATE_DIR=$T/nstate/bak XDG_STATE_HOME=$T/nstate "$BAK" adopt learnings >"$T/adopt.out" 2>&1 ) || { cat "$T/adopt.out" >&2; bad 'adopt learnings'; }
python3 -I - "$N/.claude.json" <<'PY' || bad 'adopt: .claude.json'
import json, sys
d = json.load(open(sys.argv[1])); s = d['mcpServers']
assert d['numStartups'] == 99, d                                   # the fresh machine's own file is the base
assert s['gamma']['command'] == 'NEW-gamma' and s['shared']['command'] == 'NEWER', s
assert s['alpha']['command'] == 'a', s                             # restored server added
PY
[ -f "$N/.claude.json.pre-merge" ] && [ "$(stat -c %a "$N/.claude.json")" = 600 ] || bad 'adopt: .pre-merge kept, mode kept'
for f in .codex/auth.json .hermes/.env .claude/.credentials.json; do [ ! -e "$N/$f" ] || bad "adopt restored credential $f"; done
[ -f "$N/.claude/CLAUDE.md" ] && [ -f "$N/.hermes/state.db" ] || bad 'adopt: agent files and the staged state.db are back'
[ "$(sqlite3 "$N/.hermes/state.db" 'SELECT count(*) FROM t')" = 3 ] || bad 'adopt: the restored state.db is a usable database'
[ -f "$T/nstate/bak/restored/agent-skills/skills-manifest.json" ] || bad 'adopt: skills manifest handed over in <state>/restored/agent-skills'
ok 'adopt learnings: mcpServers merged (.pre-merge), --skip-old-files semantics kept, state.db and skills manifest restored'
# --skip-old-files semantics: a file that exists is not overwritten
printf 'FRESH-MACHINE\n' >"$N/.claude/CLAUDE.md"
( HOME=$N BAK_STATE_DIR=$T/nstate/bak XDG_STATE_HOME=$T/nstate "$BAK" adopt learnings >/dev/null 2>&1 ) || bad 'second adopt'
[ "$(cat "$N/.claude/CLAUDE.md")" = FRESH-MACHINE ] || bad 'bak adopt overwrote an existing file'
grep -q -- '--skip-old-files' "$ROOT/bin/.local/bin/bak-sh" || bad 'adopt still uses --skip-old-files'
ok 'adopt never overwrites existing files'

# ============================ npx skills reinstall (install/89-agent-skills.sh) ============================
S89=$T/s89; mkdir -p "$S89/home/.agents/skills/wrangler" "$S89/npxbin" "$S89/state/restored/agent-skills"
cp "$T/nstate/bak/restored/agent-skills/skills-manifest.json" "$S89/state/restored/agent-skills/"
cat >"$S89/npxbin/npx" <<'EOF'
#!/bin/sh
# stub npx: records the call; "npx --yes skills add SRC -g -y [-a ...] --skill N ..." creates ~/.agents/skills/N unless NPX_FAIL=1
echo "$*" >>"$NPX_LOG"
[ "${NPX_FAIL:-0}" != 1 ] || { echo 'npm error network' >&2; exit 1; }
while [ $# -gt 0 ]; do [ "$1" = --skill ] && { mkdir -p "$HOME/.agents/skills/$2"; echo "name: $2" >"$HOME/.agents/skills/$2/SKILL.md"; shift; }; shift; done
EOF
chmod +x "$S89/npxbin/npx"
run89() { # extra env assignments via "$@" ; prints module output
  ( HOME=$S89/home BAK_STATE_DIR=$S89/state NPX_LOG=$S89/npx.log PATH=$S89/npxbin:$PATH_STUB "$@" sh -c '. "$1/install/lib.sh"; . "$1/install/89-agent-skills.sh"; install_agent_skills' sh "$ROOT" ) 2>&1
}
: >"$S89/npx.log"
run89 env >"$S89/o1" || bad 'install_agent_skills (reinstall) must not fail'
grep -q 'skills add cloudflare/skills' "$S89/npx.log" && grep -q -- '--skill workers-profiling' "$S89/npx.log" && grep -q 'skills add anthropics/skills.*--skill frontend-design' "$S89/npx.log" || bad 'missing skills are reinstalled from their source'
grep -q -- '--skill wrangler' "$S89/npx.log" && bad 'a skill that is already present is reinstalled'
grep -q -- '-a claude-code codex' "$S89/npx.log" || bad 'the agents the old machine used are passed along'
[ -f "$S89/home/.agents/skills/workers-profiling/SKILL.md" ] && [ -f "$S89/home/.agents/skills/frontend-design/SKILL.md" ] || bad 'skills are present after the reinstall'
ok 'npx skills reinstall: only missing skills, grouped per source, same agents'
n1=$(wc -l <"$S89/npx.log"); run89 env >"$S89/o2" || bad 'second run'; [ "$(wc -l <"$S89/npx.log")" = "$n1" ] || bad 'a second run must find nothing missing and call npx no more'
ok 'npx skills reinstall: idempotent (never reinstalls present skills)'
rm -rf "$S89/home/.agents/skills/workers-profiling"; : >"$S89/npx.log"
run89 env NPX_FAIL=1 >"$S89/o3" || bad 'a failing npx must not fail the module'
grep -q 'warn: npx skills: could not reinstall from cloudflare/skills' "$S89/o3" || bad 'a failing npx warns (and says how to do it by hand)'
ok 'npx skills reinstall: failure is a warning, not an error'
: >"$S89/npx.log"; rm -f "$S89/state/restored/agent-skills/skills-manifest.json"
run89 env >"$S89/o4" || bad 'no manifest must not fail'; [ ! -s "$S89/npx.log" ] || bad 'no manifest: npx must not run'
cp "$T/nstate/bak/restored/agent-skills/skills-manifest.json" "$S89/state/restored/agent-skills/"
( HOME=$S89/home BAK_STATE_DIR=$S89/state NPX_LOG=$S89/npx.log PATH=$PATH_NODOCKER sh -c '. "$1/install/lib.sh"; . "$1/install/89-agent-skills.sh"; install_agent_skills' sh "$ROOT" ) >"$S89/o5" 2>&1 || bad 'no npx must not fail'
grep -q 'npx not installed' "$S89/o5" && [ ! -s "$S89/npx.log" ] || bad 'no npx: skipped with a warning'
printf '{ broken' >"$S89/state/restored/agent-skills/skills-manifest.json"; run89 env >"$S89/o6" || bad 'invalid manifest must not fail'
grep -q 'cannot read' "$S89/o6" || bad 'invalid manifest: warned'
ok 'npx skills reinstall: skipped without manifest / npx, invalid manifest tolerated'

# ============================ databases ============================
fx_reset
fx_ct pg1 postgres:16 running POSTGRES_USER=appuser POSTGRES_PASSWORD=$PGPW
fx_pg pg1 app 3; fx_pg pg1 shop 2
fx_ct my1 mariadb:11 running MYSQL_ROOT_PASSWORD=$MYPW
fx_my my1 blog 3
fx_ct web nginx:1 running
fx_ct oldpg postgres:15 exited POSTGRES_USER=postgres
fx_pg oldpg legacy 4
: >"$FX/docker.log"
"$BAK" run databases >"$T/db1.out" 2>&1 || { cat "$T/db1.out" >&2; bad 'databases run'; }
snap_ls databases >"$T/db1.ls"
for f in pg1/app.dump pg1/shop.dump; do has "/databases-stage/$f\$" "$T/db1.ls" || bad "dump $f staged and in the snapshot"; done
grep -Eq '/databases-stage/my1/blog\.sql\.(zst|gz)$' "$T/db1.ls" || bad 'mysql dump staged and in the snapshot'
grep -Eq '/(web|oldpg)/|\.partial' "$T/db1.ls" && bad 'a non-db container, a stopped container or a .partial file leaked into the snapshot'
grep -q 'staged 3 dump' "$T/db1.out" || bad 'staging summary line'
[ ! -s "$FX/sudo.log" ] || bad 'plain docker works: sudo must not be used'
ok 'databases: running postgres+mysql containers dumped per database; non-db and stopped containers ignored'
grep -q 'exec web\|exec oldpg' "$FX/docker.log" && bad 'docker exec was sent to a container that is not a database'
if grep -q "$PGPW\|$MYPW" "$FX/docker.log" "$T/db1.out"; then bad 'a database password appears in docker argv or the log'; fi
grep -Eq -- ' -p[^ ]' "$FX/docker.log" && bad 'a -p<password> argument on a docker command line'
ok 'databases: no password in docker argv or the log (credentials come from the container env)'
# a dump really contains the data, taken with the container user
RESTIC_REPOSITORY=$BAK_LOCAL_REPO restic --no-lock dump latest --tag databases "$BAK_STATE_DIR/databases-stage/pg1/app.dump" 2>/dev/null | grep -q 'rows-of-app' || bad 'the staged dump holds the data'
# size warning
BAK_DB_MAX_MB=0 "$BAK" run databases >"$T/db2.out" 2>&1 || bad 'databases run with a tiny limit'
grep -q 'warn: databases: staged size exceeds BAK_DB_MAX_MB=0' "$T/db2.out" || bad 'size warning'
ok 'databases: staged size over BAK_DB_MAX_MB warns'
# failed dumps never leave a partial that looks complete; the other databases are still backed up and the run reports the failure
: >"$FX/notify.log"
fx_pg pg1 broken 1; : >"$FX/c/pg1/pg/broken/dump-fails"; fx_my my1 brokenmy 1; : >"$FX/c/my1/my/brokenmy/dump-fails"
if "$BAK" run databases >"$T/db3.out" 2>&1; then bad 'a failed dump must make the run fail (rc != 0)'; fi
grep -q 'pg_dump failed for pg1/broken' "$T/db3.out" && grep -q 'mysqldump failed for my1/brokenmy' "$T/db3.out" || bad 'failed dumps are named'
snap_ls databases >"$T/db3.ls"
grep -Eq '/broken(my)?\.|\.partial' "$T/db3.ls" && bad 'a failed dump is in the snapshot'
has '/databases-stage/pg1/app.dump$' "$T/db3.ls" || bad 'the healthy databases are still backed up'
[ -z "$(find "$BAK_STATE_DIR/databases-stage" -name '*broken*' 2>/dev/null)" ] || bad 'a partial dump file is left in the staging dir'
[ -s "$FX/notify.log" ] || bad 'failed run raises the failure notification'
rm -rf "$FX/c/pg1/pg/broken" "$FX/c/my1/my/brokenmy"
ok 'databases: failed pg_dump/mysqldump leave no partial file, are reported, the rest is backed up'
# nothing but failures: still an error, not a silent skip
fx_reset; fx_ct pg1 postgres:16 running POSTGRES_USER=appuser; fx_pg pg1 only 1; : >"$FX/c/pg1/pg/only/dump-fails"
if "$BAK" run databases >"$T/db4.out" 2>&1; then bad 'only failed dumps must fail the run'; fi
ok 'databases: when every dump fails the run fails (no silent skip)'
# the Hindsight database is backed up by learnings: skipped here unless BAK_DB_INCLUDE_HINDSIGHT=1
fx_reset; fx_ct pg1 postgres:16 running POSTGRES_USER=appuser; fx_pg pg1 app 3; fx_pg pg1 hindsight 9
"$BAK" run databases >"$T/dbh1.out" 2>&1 || bad 'databases run with a hindsight db'
snap_ls databases >"$T/dbh1.ls"
has '/pg1/app.dump$' "$T/dbh1.ls" && ! has '/pg1/hindsight.dump$' "$T/dbh1.ls" && grep -q 'hindsight skipped' "$T/dbh1.out" || bad 'the hindsight database is skipped by the databases set'
BAK_DB_INCLUDE_HINDSIGHT=1 "$BAK" run databases >"$T/dbh2.out" 2>&1 || bad 'databases run with BAK_DB_INCLUDE_HINDSIGHT=1'
snap_ls databases | grep -q '/pg1/hindsight.dump$' || bad 'BAK_DB_INCLUDE_HINDSIGHT=1 includes the hindsight database'
ok 'databases: the Hindsight database is skipped (learnings covers it); BAK_DB_INCLUDE_HINDSIGHT=1 includes it'
# docker group not active yet (fresh install, tier 2): plain docker is refused, `sudo -n docker` works -> dumps and db-load go through sudo
fx_reset; fx_ct pg1 postgres:16 running POSTGRES_USER=appuser; fx_pg pg1 app 3; fx_pg pg1 shop 2
fx_ct my1 mariadb:11 running MYSQL_ROOT_PASSWORD=$MYPW; fx_my my1 blog 3
: >"$FX/sudo.log"; : >"$FX/denied.log"; touch "$FX/nogroup"
"$BAK" run databases >"$T/dks1.out" 2>&1 || { cat "$T/dks1.out" >&2; bad 'databases through sudo'; }
snap_ls databases >"$T/dks1.ls"; has '/pg1/app.dump$' "$T/dks1.ls" && has '/pg1/shop.dump$' "$T/dks1.ls" && grep -Eq '/my1/blog\.sql\.(zst|gz)$' "$T/dks1.ls" || bad 'dumps made through sudo are in the snapshot'
grep -q '^sudo docker exec' "$FX/sudo.log" || bad 'the dumps went through sudo -n docker'
grep -q 'plain exec' "$FX/denied.log" && bad 'a plain docker exec was attempted although the group is not active'
ok 'databases: docker refused for the user but sudo -n works -> backed up through sudo'
rm -f "$FX/nogroup"
# both fail: the old clean skip, rc unchanged
touch "$FX/nogroup" "$FX/nosudo"
"$BAK" run databases >"$T/dks2.out" 2>&1 && grep -q 'docker is not reachable; skipped' "$T/dks2.out" || bad 'neither docker nor sudo docker works: clean skip, rc 0'
rm -f "$FX/nogroup" "$FX/nosudo"
ok 'databases: docker and sudo docker both unusable -> the old skip message, rc unchanged'
# nothing to dump
fx_reset; fx_ct web nginx:1 running
"$BAK" run databases >"$T/db5.out" 2>&1 && grep -q 'no running supported' "$T/db5.out" || bad 'no db containers: clean skip'
ok 'databases: no database containers is a clean skip'
# docker absent / not reachable
PATH=$PATH_NODOCKER "$BAK" run databases >"$T/db6.out" 2>&1 && grep -q 'docker unavailable; skipped' "$T/db6.out" || bad 'docker absent: clean skip'
touch "$FX/docker-down"; "$BAK" run databases >"$T/db7.out" 2>&1 && grep -q 'docker is not reachable' "$T/db7.out" || bad 'docker daemon down: clean skip'; rm -f "$FX/docker-down"
ok 'databases: docker absent or not reachable is a clean skip'
# VM skip and override
fx_reset; fx_ct pg1 postgres:16 running POSTGRES_USER=appuser; fx_pg pg1 app 3; : >"$FX/docker.log"
FAKE_VIRT=kvm "$BAK" run databases >"$T/db8.out" 2>&1 && grep -q 'skipped in VM' "$T/db8.out" || bad 'VM: databases skipped'
grep -q 'exec' "$FX/docker.log" && bad 'VM: nothing may be dumped'
FAKE_VIRT=kvm BAK_DB_IN_VM=1 "$BAK" run databases >"$T/db9.out" 2>&1 || bad 'VM with BAK_DB_IN_VM=1 runs'
grep -q 'staged 1 dump' "$T/db9.out" && snap_json databases | grep -q '"vm"' || bad 'VM override: dumped, snapshot tagged vm'
ok 'databases: skipped in a VM; BAK_DB_IN_VM=1 runs it (snapshot tagged vm)'

# ----- restore: bak adopt databases (stage) + bak db-load (load) -----
# a set with no snapshot at all (databases, downloads, home): not an error (clear message, rc 0, no retry, status done);
# an unreadable repository still fails
mkdir -p "$T/nshome"
( HOME=$T/nshome BAK_STATE_DIR=$T/nsstate/bak XDG_STATE_HOME=$T/nsstate BAK_LOCAL_REPO=$T/nsrepo "$BAK" init >/dev/null 2>&1 ) || bad 'init an empty repo'
for t in databases downloads home; do
  ( HOME=$T/nshome BAK_STATE_DIR=$T/nsstate/bak XDG_STATE_HOME=$T/nsstate BAK_LOCAL_REPO=$T/nsrepo BAK_ADOPT_FG_RETRIES=3 "$BAK" adopt $t >"$T/nsadopt.out" 2>&1 ) || { cat "$T/nsadopt.out" >&2; bad "adopt $t with no snapshot must return 0"; }
  grep -q 'no snapshot to restore' "$T/nsadopt.out" && ! grep -q 'attempt' "$T/nsadopt.out" && grep -q '^state=done' "$T/nsstate/bak/adopt-$t.status" || bad "adopt $t, no snapshot: clear message, no retries, status done"
done
for t in databases downloads home; do
  if ( HOME=$T/nshome BAK_STATE_DIR=$T/nsstate/bak XDG_STATE_HOME=$T/nsstate RESTIC_PASSWORD=wrong BAK_ADOPT_FG_RETRIES=1 "$BAK" adopt $t >"$T/nsadopt2.out" 2>&1 ); then bad "an unreadable repository must still fail adopt $t"; fi
done
ok 'adopt databases/downloads/home: no snapshot is a clean rc 0 (no retries); a real error (unreadable repo) still fails'
fx_reset
fx_ct pg1 postgres:16 running POSTGRES_USER=appuser POSTGRES_PASSWORD=$PGPW
fx_pg pg1 app 3; fx_pg pg1 shop 2; fx_pg pg1 newdb 1; fx_pg pg1 flaky 1
fx_ct my1 mariadb:11 running MYSQL_ROOT_PASSWORD=$MYPW
fx_my my1 blog 3; fx_my my1 crm 2
fx_ct gone postgres:16 running POSTGRES_USER=postgres; fx_pg gone g1 1
: >"$FX/docker.log"
"$BAK" run databases >/dev/null 2>&1 || bad 'databases run for the restore test'   # latest non-vm snapshot with all of these
RS=$T/rstate
dbload() { ( BAK_STATE_DIR=$RS/bak XDG_STATE_HOME=$RS HOME=$T/rhome "$@" ); }
adopt_db() { ( BAK_STATE_DIR=$RS/bak XDG_STATE_HOME=$RS HOME=$T/rhome "$BAK" adopt databases >"$T/adb.out" 2>&1 ); }
mkdir -p "$T/rhome"; adopt_db || { cat "$T/adb.out" >&2; bad 'adopt databases'; }
for f in pg1/app.dump pg1/shop.dump pg1/newdb.dump pg1/flaky.dump gone/g1.dump; do [ -f "$RS/bak/restored/databases/$f" ] || bad "adopt databases stages $f"; done
ls "$RS/bak/restored/databases/my1" | grep -q '^blog\.sql\.' || bad 'adopt databases stages the mysql dump'
grep -q 'NOT loaded' "$T/adb.out" || bad 'adopt databases says it did not load anything'
[ ! -s "$FX/loads.log" ] || bad 'adopt databases must not touch a database'
ok 'adopt databases: dumps staged under <state>/restored/databases, nothing loaded'
# db-load through sudo (group not active) and with everything unusable
fx_reset; fx_ct pg1 postgres:16 running POSTGRES_USER=appuser; fx_pg pg1 shop 0
: >"$FX/sudo.log"; touch "$FX/nogroup"
dbload "$BAK" db-load >"$T/dls1.out" 2>&1 || { cat "$T/dls1.out" >&2; bad 'db-load through sudo'; }
grep -q 'pg_restore shop' "$FX/loads.log" && grep -q '^sudo docker exec' "$FX/sudo.log" || bad 'db-load loaded through sudo -n docker'
fx_reset; fx_ct pg1 postgres:16 running POSTGRES_USER=appuser; fx_pg pg1 shop 0; touch "$FX/nosudo"
dbload "$BAK" db-load >"$T/dls2.out" 2>&1 && grep -q 'docker is not reachable' "$T/dls2.out" && [ ! -s "$FX/loads.log" ] || bad 'db-load with docker and sudo unusable: not reachable message, rc 0, nothing loaded'
rm -f "$FX/nogroup" "$FX/nosudo"
ok 'db-load: works through sudo when the docker group is not active; both unusable keeps the old message'
# ----- mysql GTID: new dumps carry --set-gtid-purged=OFF, stored dumps that contain the line still load twice -----
fx_reset; fx_ct my1 mysql:8.4 running MYSQL_ROOT_PASSWORD=$MYPW; fx_my my1 gt 2
: >"$FX/dump.argv"; "$BAK" run databases >"$T/gt1.out" 2>&1 || { cat "$T/gt1.out" >&2; bad 'databases run (mysql, gtid)'; }
grep -q '^mysqldump .*--set-gtid-purged=OFF' "$FX/dump.argv" || bad 'mysqldump is called with --set-gtid-purged=OFF'
fx_reset; fx_ct my2 mariadb:11 running MYSQL_ROOT_PASSWORD=$MYPW; fx_my my2 mdb 2; : >"$FX/c/my2/maria-only"
: >"$FX/dump.argv"; "$BAK" run databases >"$T/gt2.out" 2>&1 || { cat "$T/gt2.out" >&2; bad 'databases run (mariadb-dump fallback)'; }
grep -q '^mariadb-dump ' "$FX/dump.argv" && ! grep -q 'set-gtid' "$FX/dump.argv" || bad 'the mariadb-dump path has no --set-gtid-purged flag'
snap_ls databases | grep -Eq '/my2/mdb\.sql\.(zst|gz)$' || bad 'the mariadb-dump dump is in the snapshot'
ok 'databases: mysqldump gets --set-gtid-purged=OFF, the mariadb-dump fallback does not'
GS=$T/gstate; mkdir -p "$GS/bak/restored/databases/my1"
gload() { ( BAK_STATE_DIR=$GS/bak XDG_STATE_HOME=$GS HOME=$T/rhome "$@" ); }
for d in old1 old2; do
  printf -- '-- MYSQLDUMP %s\nSET @@GLOBAL.GTID_PURGED=/*!80000 '"'+'"'*/ '"'aaaa-bbbb:1-2580'"';\nSET @@GLOBAL.GTID_MODE=ON;\nCREATE TABLE t (x int);\nINSERT INTO t VALUES (1),(2);\n-- last line, no trailing newline' "$d" >"$T/$d.sql"
  gzip -c "$T/$d.sql" >"$GS/bak/restored/databases/my1/$d.sql.gz"
done
fx_reset; fx_ct my1 mysql:8.4 running MYSQL_ROOT_PASSWORD=$MYPW
gload "$BAK" db-load >"$T/gt3.out" 2>&1 || { cat "$T/gt3.out" >&2; bad 'db-load of old-style dumps'; }
grep -q 'mysql-load old1' "$FX/loads.log" && grep -q 'mysql-load old2' "$FX/loads.log" || bad 'both old-style dumps (with GTID_PURGED) load into two databases'
for d in old1 old2; do
  grep -v '^SET @@GLOBAL.GTID' "$T/$d.sql" >"$T/$d.expect"; truncate -s -1 "$T/$d.expect"   # grep adds a final newline the dump did not have
  cmp -s "$T/$d.expect" "$FX/c/my1/my/$d/loaded.sql" || bad "the filtered stream of $d is not byte-identical to the dump minus the GTID lines"
done
ok 'db-load: stored dumps containing SET @@GLOBAL.GTID_PURGED load into two databases (filtered, everything else byte-identical)'
# a failing mysql is a failed load, and what it left empty is loaded on the re-run; a database with tables is never touched
rm -f "$GS/bak/restored/databases/my1/old"*.sql.gz
gzip -c "$T/old1.sql" >"$GS/bak/restored/databases/my1/bad1.sql.gz"; gzip -c "$T/old1.sql" >"$GS/bak/restored/databases/my1/full1.sql.gz"
fx_reset; fx_ct my1 mysql:8.4 running MYSQL_ROOT_PASSWORD=$MYPW; fx_my my1 bad1 0; : >"$FX/c/my1/my/bad1/load-fails"; fx_my my1 full1 3
if gload "$BAK" db-load >"$T/gt4.out" 2>&1; then bad 'a failing mysql must make the load fail (rc != 0)'; fi
grep -q 'loading my1/bad1 failed' "$T/gt4.out" && [ "$(cat "$FX/c/my1/my/bad1/tables")" = 0 ] || bad 'a failed load is reported and leaves the database empty'
rm -f "$FX/c/my1/my/bad1/load-fails"; : >"$FX/loads.log"
gload "$BAK" db-load >"$T/gt5.out" 2>&1 || { cat "$T/gt5.out" >&2; bad 're-run db-load'; }
grep -q 'mysql-load bad1' "$FX/loads.log" && ! grep -q 'full1' "$FX/loads.log" || bad 'the database a failed load left empty is loaded on the re-run; the one with tables is untouched'
ok 'db-load: a failing mysql fails the load, the emptied database loads on the re-run, a database with tables is never touched'
# the new machine: app has data, shop exists but is empty, newdb missing, flaky: the emptiness check fails, crm has data, blog missing, container "gone" is down
fx_reset
fx_ct pg1 postgres:16 running POSTGRES_USER=appuser POSTGRES_PASSWORD=$PGPW
fx_pg pg1 app 5; printf 'LIVE-DATA\n' >"$FX/c/pg1/pg/app/data"; fx_pg pg1 shop 0; fx_pg pg1 flaky 0; : >"$FX/c/pg1/pg/flaky/check-fails"
fx_ct my1 mariadb:11 running MYSQL_ROOT_PASSWORD=$MYPW
fx_my my1 crm 4
fx_ct gone postgres:16 exited POSTGRES_USER=postgres
: >"$FX/docker.log"
dbload "$BAK" db-load --dry-run >"$T/dl0.out" 2>&1 || bad 'db-load --dry-run'
[ ! -s "$FX/loads.log" ] && grep -q 'would load pg1/shop (empty)' "$T/dl0.out" || bad 'db-load --dry-run only reports'
dbload "$BAK" db-load >"$T/dl1.out" 2>&1 || { cat "$T/dl1.out" >&2; bad 'db-load'; }
grep -q 'pg_restore app\|createdb app' "$FX/loads.log" && bad 'a non-empty database was loaded over'
[ "$(cat "$FX/c/pg1/pg/app/data")" = LIVE-DATA ] && [ "$(cat "$FX/c/pg1/pg/app/tables")" = 5 ] && [ ! -e "$FX/c/pg1/pg/app/restored" ] || bad 'the non-empty database changed'
has 'pg_restore shop' "$FX/loads.log" && [ "$(cat "$FX/c/pg1/pg/shop/tables")" = 1 ] || bad 'an empty database is loaded'
grep -q '^createdb newdb' "$FX/loads.log" && grep -q '^pg_restore newdb' "$FX/loads.log" || bad 'a missing database is created, then loaded'
grep -q 'flaky' "$FX/loads.log" && bad 'a failed emptiness check must mean skip'
grep -q 'create-db blog' "$FX/loads.log" && grep -q 'mysql-load blog' "$FX/loads.log" || bad 'a missing mysql database is created and loaded'
grep -q 'crm' "$FX/loads.log" && bad 'a non-empty mysql database was loaded over'
grep -q 'g1' "$FX/loads.log" && bad 'a container that is not running was touched'
grep -qi 'drop' "$FX/docker.log" && bad 'something tried to drop a database'
grep -q 'rows-of-blog' "$FX/c/my1/my/blog/loaded.sql" || bad 'the mysql dump content reached the database (decompressed)'
if grep -q "$PGPW\|$MYPW" "$FX/docker.log" "$T/dl1.out"; then bad 'a password in docker argv or db-load output'; fi
grep -q 'left unchanged' "$T/dl1.out" && grep -q 'not running' "$T/dl1.out" || bad 'db-load explains what it left alone'
ok 'db-load: loads only into missing or empty databases; non-empty, unverifiable and stopped-container ones are left unchanged; nothing is dropped'
: >"$FX/loads.log"; dbload "$BAK" db-load >/dev/null 2>&1 || bad 'second db-load'
[ ! -s "$FX/loads.log" ] || bad 'a second db-load must find everything loaded and change nothing'
ok 'db-load: idempotent (loaded databases now count as non-empty)'
# an unanswerable existence check is NOT "missing": nothing is created or loaded
fx_reset; fx_ct pg1 postgres:16 running POSTGRES_USER=appuser; touch "$FX/c/pg1/psql-broken"
fx_ct my1 mariadb:11 running MYSQL_ROOT_PASSWORD=$MYPW; touch "$FX/c/my1/mysql-broken"
dbload "$BAK" db-load >"$T/dl2.out" 2>&1 || bad 'db-load with broken clients still returns 0 (nothing failed, all skipped)'
[ ! -s "$FX/loads.log" ] || bad 'unverifiable databases must not be created or loaded'
ok 'db-load: a failed existence/emptiness check means skip, never create or load'
# garbage answer (non-numeric) is not "empty"
fx_reset; fx_ct pg1 postgres:16 running POSTGRES_USER=appuser; for d in app shop newdb flaky; do fx_pg pg1 $d 0; : >"$FX/c/pg1/pg/$d/garbage"; done
dbload "$BAK" db-load >/dev/null 2>&1; [ ! -s "$FX/loads.log" ] || bad 'a non-numeric emptiness answer was treated as empty'
ok 'db-load: a non-numeric emptiness answer is not "empty"'
( PATH=$PATH_NODOCKER; dbload "$BAK" db-load ) >"$T/dl3.out" 2>&1 && grep -q 'docker is not installed' "$T/dl3.out" || bad 'db-load without docker leaves the dumps'
ok 'db-load: docker absent leaves the dumps staged'

# ============================ home ============================
for f in .bash_history .psql_history .mysql_history .zsh_history other.txt rec1.mp4 rec2.webm; do printf 'x\n' >"$HOME/$f"; done
mkdir -p "$HOME/notes" "$HOME/Backups" "$HOME/clipboard" "$HOME/ai-examples" "$HOME/Videos" "$HOME/misc"
for f in notes/n.md Backups/b.txt clipboard/c.txt ai-examples/e.md Videos/deep.mp4 misc/m.txt; do printf 'x\n' >"$HOME/$f"; done
"$BAK" run home >"$T/home.out" 2>&1 || { cat "$T/home.out" >&2; bad 'home run'; }
snap_ls home >"$T/home.ls"
for f in .bash_history .psql_history .mysql_history notes/n.md Backups/b.txt clipboard/c.txt ai-examples/e.md rec1.mp4 rec2.webm; do has "$HOME/$f\$" "$T/home.ls" || bad "home set misses $f"; done
for f in .zsh_history other.txt Videos/deep.mp4 misc/m.txt; do has "$HOME/$f\$" "$T/home.ls" && bad "home set picked up $f (not listed)"; done
ok 'home: the listed files/dirs and top-level recordings are backed up, other files are ignored'
BAK_HOME_MAX_MB=0 "$BAK" run home >"$T/home2.out" 2>&1 || bad 'home run with tiny limit'; grep -q 'warn: home: size exceeds BAK_HOME_MAX_MB=0' "$T/home2.out" || bad 'home size warning'
ok 'home: size over BAK_HOME_MAX_MB warns'
mkdir -p "$T/emptyhome"; ( HOME=$T/emptyhome BAK_STATE_DIR=$T/estate/bak XDG_STATE_HOME=$T/estate BAK_LOCAL_REPO=$T/erepo "$BAK" run home >"$T/home3.out" 2>&1 ) && grep -q 'home: no matching files' "$T/home3.out" || bad 'home with nothing to back up is a clean skip'
# restore: merged into a fresh HOME without overwriting
oldh=$HOME; HN=$T/homenew; mkdir -p "$HN"; printf 'NEW\n' >"$HN/.bash_history"
( HOME=$HN BAK_STATE_DIR=$T/hstate/bak XDG_STATE_HOME=$T/hstate BAK_OLD_HOME=$oldh "$BAK" adopt home >"$T/adopt-home.out" 2>&1 ) || { cat "$T/adopt-home.out" >&2; bad 'adopt home'; }
[ -f "$HN/notes/n.md" ] && [ -f "$HN/rec1.mp4" ] && [ "$(cat "$HN/.bash_history")" = NEW ] || bad 'adopt home restores the files and keeps existing ones'
ok 'adopt home: restored without overwriting existing files'

# ============================ status, retention, units ============================
"$BAK" status >"$T/status1" 2>&1 || true
for t in databases downloads home; do grep -Eq "^  $t: [0-9a-f]+, .* ago  ok" "$T/status1" || bad "status: $t after its run is ok (not STALE: weekly/daily limits)"; done
ok 'bak status: databases/downloads/home show their snapshot and are not flagged stale'
: >"$FX/forget.log"; "$BAK" forget --dry-run >/dev/null 2>&1 || true
grep -q -- '--tag databases --keep-daily 3 --keep-weekly 2' "$FX/forget.log" || bad 'retention entry for databases'
grep -q -- '--tag downloads --keep-weekly 4 --keep-monthly 3' "$FX/forget.log" || bad 'retention entry for downloads'
grep -q -- '--tag home --keep-weekly 4 --keep-monthly 3' "$FX/forget.log" || bad 'retention entry for home'
ok 'per-tag retention entries exist for databases, downloads, home'
for t in databases downloads home; do test -f "$ROOT/systemd/.config/systemd/user/bak-$t.timer" && test -f "$ROOT/systemd/.config/systemd/user/bak-$t.service" && grep -q "bak run $t" "$ROOT/systemd/.config/systemd/user/bak-$t.service" && grep -q "bak-$t.timer" "$ROOT/install/93-backup.sh" || bad "$t timer enablement"; done
ok 'new timer units and enablement'

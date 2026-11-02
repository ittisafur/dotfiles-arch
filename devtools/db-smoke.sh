#!/usr/bin/env sh
# Smoke-test local Docker MySQL + Postgres over TCP (same path as Beekeeper).
# Usage: ./devtools/db-smoke.sh
set -eu

_root=$(CDPATH= cd -- "$(dirname "$0")/.." && pwd)
_fail=0
_tmp="devsmoke_$$"

_ok() { printf 'ok  %s\n' "$1"; }
_bad() { printf 'FAIL %s\n' "$1"; _fail=$((_fail + 1)); }

if [ -f "$HOME/.env" ]; then
  set -a
  # shellcheck disable=SC1090
  . "$HOME/.env"
  set +a
fi

: "${MYSQL_USER:=undefined}"
: "${MYSQL_PASSWORD:=password}"
: "${POSTGRES_USER:=undefined}"
: "${POSTGRES_PASSWORD:=password}"

export PATH="${HOME}/.local/bin:${PATH}"

echo "=== MySQL (127.0.0.1:3306) ==="
if ! command -v mysql >/dev/null 2>&1; then
  _bad "mysql client missing"
else
  _mysql() {
    mysql --protocol=TCP -h 127.0.0.1 -P 3306 -u "$MYSQL_USER" -p"$MYSQL_PASSWORD" "$@" 2>/dev/null
  }
  if ! _mysql -e "SELECT 1" >/dev/null; then
    _bad "mysql TCP connect as $MYSQL_USER"
  else
    _ok "mysql TCP connect as $MYSQL_USER"
    _grants=$(_mysql -N -e "SHOW GRANTS FOR CURRENT_USER()" || true)
    case "$_grants" in
      *"ON *.*"*|*"ALL PRIVILEGES"*)
        _ok "mysql global privileges"
        ;;
      *)
        _bad "mysql missing global ALL / *.* (got: $(printf '%s' "$_grants" | head -c 120))"
        ;;
    esac
    if _mysql -e "
CREATE DATABASE IF NOT EXISTS ${_tmp};
USE ${_tmp};
CREATE TABLE IF NOT EXISTS t (id INT PRIMARY KEY, n VARCHAR(32));
INSERT INTO t (id, n) VALUES (1, 'ok') ON DUPLICATE KEY UPDATE n=VALUES(n);
SELECT n FROM t WHERE id=1;
DROP DATABASE ${_tmp};
" | grep -qx ok; then
      _ok "mysql create / CRUD / drop database"
    else
      _bad "mysql create / CRUD / drop database"
    fi
  fi
fi

echo "=== Postgres (127.0.0.1:5432) ==="
if ! command -v psql >/dev/null 2>&1; then
  _bad "psql client missing"
else
  _psql() {
    PGPASSWORD="$POSTGRES_PASSWORD" psql -h 127.0.0.1 -p 5432 -U "$POSTGRES_USER" -d postgres -v ON_ERROR_STOP=1 "$@"
  }
  if ! _psql -c "SELECT 1" >/dev/null 2>&1; then
    _bad "psql TCP connect as $POSTGRES_USER"
  else
    _ok "psql TCP connect as $POSTGRES_USER"
    _super=$(_psql -Atc "SELECT rolsuper FROM pg_roles WHERE rolname = current_user;" 2>/dev/null || echo f)
    if [ "$_super" = "t" ]; then
      _ok "postgres SUPERUSER"
    else
      _bad "postgres user is not SUPERUSER"
    fi
    if _psql -c "DROP DATABASE IF EXISTS ${_tmp};" >/dev/null 2>&1 \
      && _psql -c "CREATE DATABASE ${_tmp};" >/dev/null 2>&1 \
      && PGPASSWORD="$POSTGRES_PASSWORD" psql -h 127.0.0.1 -p 5432 -U "$POSTGRES_USER" -d "$_tmp" -v ON_ERROR_STOP=1 -c "
CREATE TABLE t (id INT PRIMARY KEY, n TEXT);
INSERT INTO t VALUES (1, 'ok');
" >/dev/null 2>&1 \
      && [ "$(PGPASSWORD="$POSTGRES_PASSWORD" psql -h 127.0.0.1 -p 5432 -U "$POSTGRES_USER" -d "$_tmp" -Atc "SELECT n FROM t WHERE id = 1;" 2>/dev/null)" = ok ] \
      && _psql -c "DROP DATABASE ${_tmp};" >/dev/null 2>&1; then
      _ok "postgres create / CRUD / drop database"
    else
      _bad "postgres create / CRUD / drop database"
      _psql -c "DROP DATABASE IF EXISTS ${_tmp};" >/dev/null 2>&1 || true
    fi
  fi
fi

echo
echo "=== Beekeeper / GUI connection (SSL off) ==="
printf 'MySQL     host=127.0.0.1  port=3306  user=%s  password=<MYSQL_PASSWORD from ~/.env>  default DB=%s\n' \
  "$MYSQL_USER" "${MYSQL_DATABASE:-undefined}"
printf 'Postgres  host=127.0.0.1  port=5432  user=%s  password=<POSTGRES_PASSWORD from ~/.env>  default DB=%s\n' \
  "$POSTGRES_USER" "${POSTGRES_DB:-postgres}"
echo "Use 127.0.0.1 — not localhost (Linux localhost → Unix socket)."
echo

if [ "$_fail" -ne 0 ]; then
  echo "db-smoke FAILED ($_fail)"
  exit 1
fi
echo "db-smoke passed"

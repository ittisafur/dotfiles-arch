# shellcheck shell=sh
# MySQL 9.7 LTS via Docker + client tools. Credentials from ~/.env.

_docker() {
  if docker info >/dev/null 2>&1; then
    docker "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo docker "$@"
  else
    die "docker not usable"
  fi
}

_compose() {
  _file=$1
  shift
  _envf="$HOME/.env"
  if docker compose version >/dev/null 2>&1; then
    if docker info >/dev/null 2>&1; then
      docker compose --env-file "$_envf" -f "$_file" "$@"
    else
      sudo docker compose --env-file "$_envf" -f "$_file" "$@"
    fi
  else
    die "docker compose unavailable"
  fi
}

_load_env() {
  if [ -f "$HOME/.env" ]; then
    set -a
    # shellcheck disable=SC1090
    . "$HOME/.env"
    set +a
  fi
  : "${MYSQL_USER:=undefined}"
  : "${MYSQL_PASSWORD:?MYSQL_PASSWORD missing in ~/.env}"
  : "${MYSQL_DATABASE:=undefined}"
  : "${MYSQL_ROOT_PASSWORD:=$MYSQL_PASSWORD}"
  export MYSQL_USER MYSQL_PASSWORD MYSQL_DATABASE MYSQL_ROOT_PASSWORD
}

install_mysql() {
  need_cmd docker
  _load_env

  # Real MySQL-protocol client (NOT MariaDB — causes socket/auth collisions)
  # Check /usr/bin/mysql, not `command -v mysql`: the stowed ~/.local/bin/mysql TCP wrapper
  # always exists and would hide a missing real client on a fresh machine.
  if [ -x /usr/bin/mysql ] && /usr/bin/mysql --version 2>&1 | grep -qi mariadb; then
    warn "MariaDB mysql client detected — remove it and install percona-server-clients"
  fi
  if [ ! -x /usr/bin/mysql ]; then
    _repo_add percona-server-clients || warn "percona-server-clients missing"
  else
    log "mysql client: $(/usr/bin/mysql --version 2>/dev/null | head -n1)"
  fi
  # Default TCP client config (bare `mysql` must not use /run/mysqld socket)
  if [ ! -f "$HOME/.my.cnf" ]; then
    cat >"$HOME/.my.cnf" <<EOF
[client]
host=127.0.0.1
port=3306
user=${MYSQL_USER:-undefined}
password=${MYSQL_PASSWORD}

[mysql]
database=${MYSQL_DATABASE:-undefined}
EOF
    chmod 600 "$HOME/.my.cnf"
    log "wrote ~/.my.cnf (TCP → Docker MySQL)"
  fi

  _compose_file="$DOTFILES_ROOT/devtools/mysql/docker-compose.yml"
  [ -f "$_compose_file" ] || die "missing $_compose_file"

  # Major bump 8.4 → 9.7: drop old container/volume (data dir not in-place upgradeable)
  if _docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx mysql8; then
    log "removing legacy mysql8 (8.4) for MySQL 9.7 cutover"
    _compose "$_compose_file" down 2>/dev/null || true
    _docker rm -f mysql8 2>/dev/null || true
    _docker volume rm mysql8_data 2>/dev/null || \
      _docker volume rm mysql_mysql8_data 2>/dev/null || true
  fi

  if _docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx mysql97; then
    log "container mysql97 exists — recreating with ~/.env credentials"
    _compose "$_compose_file" up -d --force-recreate
  else
    log "starting MySQL 9.7.4 via compose"
    _compose "$_compose_file" up -d
  fi

  _i=0
  while [ "$_i" -lt 60 ]; do
    if _docker exec mysql97 mysqladmin ping -h 127.0.0.1 -uroot -p"$MYSQL_ROOT_PASSWORD" --silent >/dev/null 2>&1; then
      log "mysql97 ready on 127.0.0.1:3306 (user=$MYSQL_USER)"
      break
    fi
    _i=$((_i + 1))
    sleep 1
  done

  # Official image MYSQL_USER only gets ALL on MYSQL_DATABASE — elevate to full admin
  _docker exec mysql97 mysql -uroot -p"$MYSQL_ROOT_PASSWORD" -e "
CREATE USER IF NOT EXISTS '${MYSQL_USER}'@'%' IDENTIFIED BY '${MYSQL_PASSWORD}';
ALTER USER '${MYSQL_USER}'@'%' IDENTIFIED BY '${MYSQL_PASSWORD}';
GRANT ALL PRIVILEGES ON *.* TO '${MYSQL_USER}'@'%' WITH GRANT OPTION;
FLUSH PRIVILEGES;
" >/dev/null 2>&1 \
    && log "granted ALL PRIVILEGES WITH GRANT OPTION to ${MYSQL_USER}@%" \
    || warn "could not elevate ${MYSQL_USER} MySQL privileges"

  if [ -f "$HOME/.env" ] && ! grep -q '^MYSQL_URL=' "$HOME/.env" 2>/dev/null; then
    printf '\nMYSQL_URL=mysql://%s:%s@127.0.0.1:3306/%s\n' \
      "$MYSQL_USER" "$MYSQL_PASSWORD" "$MYSQL_DATABASE" >>"$HOME/.env"
    log "appended MYSQL_URL to ~/.env"
  fi

  if [ -x "$DOTFILES_ROOT/devtools/db-smoke.sh" ]; then
    if "$DOTFILES_ROOT/devtools/db-smoke.sh" >/tmp/db-smoke-mysql.out 2>&1; then
      log "db-smoke OK (after mysql)"
    else
      warn "db-smoke failed after mysql — see /tmp/db-smoke-mysql.out"
      sed -n '1,20p' /tmp/db-smoke-mysql.out 2>/dev/null | while IFS= read -r _l; do log "  $_l"; done
    fi
  fi
}

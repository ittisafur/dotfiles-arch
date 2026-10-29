# shellcheck shell=sh
# MySQL 8 via Docker + client tools. Credentials from ~/.env.

_pkg_present() {
  pacman -Q "$1" >/dev/null 2>&1
}

_repo_add() {
  _pkg=$1
  if _pkg_present "$_pkg"; then
    log "present: $_pkg"
    return 0
  fi
  need_cmd omarchy
  log "pkg: $_pkg"
  omarchy pkg add "$_pkg" || warn "failed: $_pkg"
}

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
  if command -v mysql >/dev/null 2>&1 && mysql --version 2>&1 | grep -qi mariadb; then
    warn "MariaDB mysql client detected — remove it and install percona-server-clients"
  fi
  if ! command -v mysql >/dev/null 2>&1; then
    _repo_add percona-server-clients || warn "percona-server-clients missing"
  else
    log "mysql client: $(mysql --version 2>/dev/null | head -n1)"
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

  if _docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx mysql8; then
    log "container mysql8 exists — recreating with ~/.env credentials"
    _compose "$_compose_file" up -d --force-recreate
  else
    log "starting MySQL 8 via compose"
    _compose "$_compose_file" up -d
  fi

  _i=0
  while [ "$_i" -lt 40 ]; do
    if _docker exec mysql8 mysqladmin ping -h 127.0.0.1 -uroot -p"$MYSQL_ROOT_PASSWORD" --silent >/dev/null 2>&1; then
      log "mysql8 ready on 127.0.0.1:3306 (user=$MYSQL_USER)"
      break
    fi
    _i=$((_i + 1))
    sleep 1
  done

  if [ -f "$HOME/.env" ] && ! grep -q '^MYSQL_URL=' "$HOME/.env" 2>/dev/null; then
    printf '\nMYSQL_URL=mysql://%s:%s@127.0.0.1:3306/%s\n' \
      "$MYSQL_USER" "$MYSQL_PASSWORD" "$MYSQL_DATABASE" >>"$HOME/.env"
    log "appended MYSQL_URL to ~/.env"
  fi
}

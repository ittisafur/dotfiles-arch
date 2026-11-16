# shellcheck shell=sh
# PostgreSQL 18.6 via Docker + client tools. Credentials from ~/.env.

_docker() {
  if docker info >/dev/null 2>&1; then
    docker "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo docker "$@"
  else
    die "docker not usable (permission denied and no sudo)"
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
  : "${POSTGRES_USER:=undefined}"
  : "${POSTGRES_PASSWORD:?POSTGRES_PASSWORD missing in ~/.env}"
  : "${POSTGRES_DB:=postgres}"
  export POSTGRES_USER POSTGRES_PASSWORD POSTGRES_DB
}

# MySQL-style client defaults: TCP → Docker (bare `psql` / `psql -U …`).
# Password stays in ~/.pgpass only — never in environment.d.
_write_postgres_client_defaults() {
  _pgpass="$HOME/.pgpass"
  cat >"$_pgpass" <<EOF
127.0.0.1:5432:*:${POSTGRES_USER}:${POSTGRES_PASSWORD}
localhost:5432:*:${POSTGRES_USER}:${POSTGRES_PASSWORD}
EOF
  chmod 600 "$_pgpass"
  log "wrote ~/.pgpass (TCP → Docker Postgres)"

  mkdir -p "$HOME/.config/environment.d"
  cat >"$HOME/.config/environment.d/postgres-docker.conf" <<EOF
# Docker Postgres client defaults (install/90-postgres.sh). Password: ~/.pgpass
PGHOST=127.0.0.1
PGPORT=5432
PGUSER=${POSTGRES_USER}
PGDATABASE=${POSTGRES_DB}
EOF
  log "wrote ~/.config/environment.d/postgres-docker.conf"
  systemctl --user daemon-reload 2>/dev/null || true

  export PGHOST=127.0.0.1
  export PGPORT=5432
  export PGUSER="$POSTGRES_USER"
  export PGDATABASE="$POSTGRES_DB"
  # Prefer .pgpass over env password for client checks
  unset PGPASSWORD 2>/dev/null || true
}

install_postgres() {
  need_cmd docker
  _load_env
  _write_postgres_client_defaults

  _repo_add postgresql-libs
  _repo_add postgresql
  if ! command -v pgcli >/dev/null 2>&1; then
    omarchy pkg aur add pgcli 2>/dev/null || warn "pgcli optional — skipped"
  else
    log "present: pgcli"
  fi

  _compose_file="$DOTFILES_ROOT/devtools/postgres/docker-compose.yml"
  [ -f "$_compose_file" ] || die "missing $_compose_file"

  # Wipe volume only on explicit reset (re-running bootstrap must keep data)
  if [ "${FORCE_DB_RESET:-0}" = "1" ]; then
    log "FORCE_DB_RESET=1 — removing postgres18 volume"
    _compose "$_compose_file" down 2>/dev/null || _docker rm -f postgres18 2>/dev/null || true
    _docker volume rm postgres18_data 2>/dev/null || \
      _docker volume rm postgres_postgres18_data 2>/dev/null || true
  elif _docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx postgres18; then
    log "postgres18 present — recreating container, keeping volume"
  fi

  log "starting Postgres 18.6 via compose"
  _compose "$_compose_file" up -d --force-recreate

  _i=0
  while [ "$_i" -lt 40 ]; do
    if _docker exec postgres18 pg_isready -U "$POSTGRES_USER" >/dev/null 2>&1; then
      log "postgres18 ready on 127.0.0.1:5432 (user=$POSTGRES_USER)"
      break
    fi
    _i=$((_i + 1))
    sleep 1
  done

  # POSTGRES_USER is already the bootstrap superuser; reinforce full admin attrs
  _docker exec -e PGPASSWORD="$POSTGRES_PASSWORD" postgres18 \
    psql -U "$POSTGRES_USER" -d postgres -v ON_ERROR_STOP=1 \
    -c "ALTER USER \"$POSTGRES_USER\" WITH SUPERUSER CREATEDB CREATEROLE REPLICATION BYPASSRLS;" \
    >/dev/null 2>&1 \
    && log "postgres role $POSTGRES_USER: SUPERUSER + CREATEDB + CREATEROLE" \
    || warn "could not reinforce postgres superuser attrs for $POSTGRES_USER"

  if [ -f "$HOME/.env" ]; then
    if grep -q '^DATABASE_URL=' "$HOME/.env" 2>/dev/null; then
      :
    else
      printf '\nDATABASE_URL=postgresql://%s:%s@127.0.0.1:5432/%s\n' \
        "$POSTGRES_USER" "$POSTGRES_PASSWORD" "$POSTGRES_DB" >>"$HOME/.env"
      log "appended DATABASE_URL to ~/.env"
    fi
  fi

  if command -v psql >/dev/null 2>&1; then
    # Bare -U (no -h): relies on PGHOST + ~/.pgpass — MySQL-style UX
    if env -u PGPASSWORD PGHOST=127.0.0.1 PGPORT=5432 \
      psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c 'SELECT version();' >/dev/null 2>&1; then
      log "psql connectivity OK (PGHOST + .pgpass, no -h)"
    else
      warn "psql could not connect yet"
    fi
  fi

  if [ -x "$DOTFILES_ROOT/devtools/db-smoke.sh" ]; then
    if "$DOTFILES_ROOT/devtools/db-smoke.sh" >/tmp/db-smoke-postgres.out 2>&1; then
      log "db-smoke OK (after postgres)"
    else
      warn "db-smoke failed after postgres — see /tmp/db-smoke-postgres.out"
      sed -n '1,20p' /tmp/db-smoke-postgres.out 2>/dev/null | while IFS= read -r _l; do log "  $_l"; done
    fi
  fi
}

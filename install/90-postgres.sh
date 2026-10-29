# shellcheck shell=sh
# PostgreSQL 18 via Docker + client tools. Credentials from ~/.env.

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

install_postgres() {
  need_cmd docker
  _load_env

  _repo_add postgresql-libs
  _repo_add postgresql
  if ! command -v pgcli >/dev/null 2>&1; then
    omarchy pkg aur add pgcli 2>/dev/null || warn "pgcli optional — skipped"
  else
    log "present: pgcli"
  fi

  _compose_file="$DOTFILES_ROOT/devtools/postgres/docker-compose.yml"
  [ -f "$_compose_file" ] || die "missing $_compose_file"

  # Volume may have been initialized as different user — recreate volume if needed
  if _docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx postgres18; then
    log "recreating postgres18 with ~/.env credentials"
    _compose "$_compose_file" down 2>/dev/null || _docker rm -f postgres18 2>/dev/null || true
    # Old trust volume is incompatible with password auth user change → fresh volume
    _docker volume rm postgres18_data 2>/dev/null || \
      _docker volume rm postgres_postgres18_data 2>/dev/null || true
  fi

  log "starting Postgres 18 via compose"
  _compose "$_compose_file" up -d

  _i=0
  while [ "$_i" -lt 30 ]; do
    if _docker exec postgres18 pg_isready -U "$POSTGRES_USER" >/dev/null 2>&1; then
      log "postgres18 ready on 127.0.0.1:5432 (user=$POSTGRES_USER)"
      break
    fi
    _i=$((_i + 1))
    sleep 1
  done

  if [ -f "$HOME/.env" ]; then
    if grep -q '^DATABASE_URL=' "$HOME/.env" 2>/dev/null; then
      # refresh DATABASE_URL in place is messy — append note only if missing password form
      :
    else
      printf '\nDATABASE_URL=postgresql://%s:%s@127.0.0.1:5432/%s\n' \
        "$POSTGRES_USER" "$POSTGRES_PASSWORD" "$POSTGRES_DB" >>"$HOME/.env"
      log "appended DATABASE_URL to ~/.env"
    fi
  fi

  if command -v psql >/dev/null 2>&1; then
    if PGPASSWORD="$POSTGRES_PASSWORD" psql -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
      -c 'SELECT version();' >/dev/null 2>&1; then
      log "psql connectivity OK"
    else
      warn "psql could not connect yet"
    fi
  fi
}

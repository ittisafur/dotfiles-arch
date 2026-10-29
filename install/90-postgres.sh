# shellcheck shell=sh
# PostgreSQL full local suite: Docker Postgres 18 + client tools.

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
  if docker compose version >/dev/null 2>&1; then
    if docker info >/dev/null 2>&1; then
      docker compose -f "$_file" "$@"
    else
      sudo docker compose -f "$_file" "$@"
    fi
  else
    die "docker compose unavailable"
  fi
}

install_postgres() {
  need_cmd docker

  # Client / tooling
  _repo_add postgresql-libs
  # Full client utilities (psql, pg_dump, …) — Arch ships them in postgresql
  _repo_add postgresql
  # Optional nicer CLI
  if ! command -v pgcli >/dev/null 2>&1; then
    omarchy pkg aur add pgcli 2>/dev/null || warn "pgcli optional — skipped"
  else
    log "present: pgcli"
  fi

  _compose_file="$DOTFILES_ROOT/devtools/postgres/docker-compose.yml"
  if [ ! -f "$_compose_file" ]; then
    die "missing $_compose_file"
  fi

  # Prefer compose; fall back to Omarchy-style one-shot if compose fails
  if _docker ps -a --format '{{.Names}}' 2>/dev/null | grep -qx postgres18; then
    log "container postgres18 exists — ensuring started"
    _docker start postgres18 >/dev/null 2>&1 || \
      _compose "$_compose_file" up -d
  else
    log "starting Postgres 18 via compose"
    _compose "$_compose_file" up -d || {
      warn "compose failed — falling back to docker run"
      _docker volume create postgres18_data >/dev/null 2>&1 || true
      _docker run -d --restart unless-stopped \
        -p "127.0.0.1:5432:5432" \
        --name=postgres18 \
        -e POSTGRES_HOST_AUTH_METHOD=trust \
        -e POSTGRES_USER=postgres \
        -e POSTGRES_DB=postgres \
        -v postgres18_data:/var/lib/postgresql \
        postgres:18
    }
  fi

  # Wait for readiness
  _i=0
  while [ "$_i" -lt 30 ]; do
    if _docker exec postgres18 pg_isready -U postgres >/dev/null 2>&1; then
      log "postgres18 ready on 127.0.0.1:5432"
      break
    fi
    _i=$((_i + 1))
    sleep 1
  done

  # Local connection helpers in ~/.env.example already; append DATABASE_URL if missing
  if [ -f "$HOME/.env" ] && ! grep -q '^DATABASE_URL=' "$HOME/.env" 2>/dev/null; then
    printf '\n# Local Docker Postgres (trust auth on localhost)\nDATABASE_URL=postgresql://postgres@127.0.0.1:5432/postgres\n' >>"$HOME/.env"
    log "appended DATABASE_URL to ~/.env"
  fi

  if command -v psql >/dev/null 2>&1; then
    if PGPASSWORD= psql -h 127.0.0.1 -U postgres -d postgres -c 'SELECT version();' >/dev/null 2>&1; then
      log "psql connectivity OK"
    else
      warn "psql could not connect yet — try: psql -h 127.0.0.1 -U postgres"
    fi
  fi
}

# Docker DB client defaults for interactive shells (MySQL-style bare CLI).
# Password: ~/.pgpass (Postgres) / ~/.my.cnf (MySQL). Never export DB passwords here.
# Install also writes ~/.config/environment.d/postgres-docker.conf for login sessions.

: "${POSTGRES_USER:=undefined}"
: "${POSTGRES_DB:=postgres}"

# Prefer Docker TCP over Unix socket (/run/postgresql) — same idea as ~/.my.cnf host=
export PGHOST="${PGHOST:-127.0.0.1}"
export PGPORT="${PGPORT:-5432}"
export PGUSER="${PGUSER:-$POSTGRES_USER}"
export PGDATABASE="${PGDATABASE:-$POSTGRES_DB}"

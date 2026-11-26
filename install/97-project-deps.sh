# shellcheck shell=sh
# Per-project dependency install (tier 2, after repos/restore/devtools): every project dir under
# ~/Works and ~/Projects with a lockfile gets its installer, so `pnpm test` / `uv run` work right away.
#   pnpm-lock.yaml > bun.lock(b) > yarn.lock > package-lock.json   (one JS installer per dir)
#   uv.lock > poetry.lock   ·   Cargo.lock: cargo fetch   ·   go.sum: go mod download   ·   composer.lock
# Each project has a timeout and its own log (installer + mise output); the run ends with a summary and
# returns non-zero when any project failed (failed=<list> in project-deps.status -> tier-2 notification).
# Third-party clones (repos.tsv class fork/ref) are left alone unless PROJECT_DEPS_ALL=1.
# A project is skipped when its success stamp (project-deps/stamps/, written only after an install exits 0,
# holding the lockfile sha256) matches the current lockfile and the dependency dir still exists.
# Env: PROJECT_DEPS_ROOTS (default "$HOME/Works $HOME/Projects"), PROJECT_DEPS_TIMEOUT seconds (600),
#      PROJECT_DEPS_DEPTH (6), PROJECT_DEPS_ALL=1.

_pd_logdir() {
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/project-deps"
}

# _pd_log dir : the project's log file.
_pd_log() {
  printf '%s/%s.log\n' "$(_pd_logdir)" "$(printf '%s' "${1#"$HOME"/}" | tr '/ ' '__')"
}

# _pd_stamp dir lockfile : success stamp for this project + lockfile (holds the lockfile's sha256).
_pd_stamp() {
  printf '%s/stamps/%s--%s.ok\n' "$(_pd_logdir)" "$(printf '%s' "${1#"$HOME"/}" | tr '/ ' '__')" "$2"
}

_pd_sum() { sha256sum "$1" 2>/dev/null | cut -d' ' -f1; }

# _pd_fresh dir lockfile depdir : 0 when a previous install of exactly this lockfile succeeded (stamp
# written only after success, keyed by the lockfile hash) and the dependency dir (if any) still exists.
# Not node_modules mtime: restores and interrupted installs leave misleading timestamps.
_pd_fresh() {
  _st=$(_pd_stamp "$1" "$2")
  [ -r "$_st" ] || return 1
  [ -z "$3" ] || [ -d "$1/$3" ] || return 1
  [ "$(cat "$_st" 2>/dev/null)" = "$(_pd_sum "$1/$2")" ]
}

_pd_fail() { # dir name why
  warn "  $2: FAILED ($3; log: $(_pd_log "$1"))"
  PD_FAIL=$((PD_FAIL + 1))
  case " $PD_FAIL_LIST " in *" ${1#"$HOME"/} "*) ;; *) PD_FAIL_LIST="$PD_FAIL_LIST ${1#"$HOME"/}" ;; esac
}

# _pd_run dir name lockfile depdir cmd... : skip when fresh, else run the installer with a timeout
# (output to the project's log) and write the success stamp only when it exits 0.
_pd_run() {
  _d=$1; _n=$2; _lk=$3; _dep=$4; shift 4
  _tool=$1
  if _pd_fresh "$_d" "$_lk" "$_dep"; then
    log "  $_n: ${_dep:-deps} up to date ($_lk unchanged since the last successful $_tool run)"
    return 0
  fi
  if ! command -v "$_tool" >/dev/null 2>&1; then
    log "  $_n: skip ($_tool missing)"
    PD_SKIP=$((PD_SKIP + 1))
    return 0
  fi
  _lf=$(_pd_log "$_d")
  _st=$(_pd_stamp "$_d" "$_lk")
  rm -f "$_st"
  printf '==== %s  %s: %s\n' "$(date '+%F %T')" "$_d" "$*" >>"$_lf"
  _t0=$(date +%s)
  if ( cd "$_d" && CI=1 timeout "${PROJECT_DEPS_TIMEOUT:-600}" "$@" ) </dev/null >>"$_lf" 2>&1; then
    log "  $_n: ok ($* , $(( $(date +%s) - _t0 ))s)"
    PD_OK=$((PD_OK + 1))
    ensure_dir "$(dirname "$_st")"
    _pd_sum "$_d/$_lk" >"$_st"
  else
    _rc=$?
    [ "$_rc" -eq 124 ] && _why="timeout" || _why="exit $_rc"
    _pd_fail "$_d" "$_n" "$* , $_why"
  fi
}

_pd_project() {
  _d=$1
  _n=${_d#"$HOME"/}
  # Project-local mise tools (e.g. HRH .mise.toml pins node); only reached for our own repos.
  for _mt in .mise.toml mise.toml .tool-versions; do
    if [ -f "$_d/$_mt" ] && command -v mise >/dev/null 2>&1; then
      _lf=$(_pd_log "$_d")
      printf '==== %s  %s: mise install --yes (%s)\n' "$(date '+%F %T')" "$_d" "$_mt" >>"$_lf"
      ( cd "$_d" && timeout "${PROJECT_DEPS_TIMEOUT:-600}" mise install --yes ) </dev/null >>"$_lf" 2>&1 \
        || _pd_fail "$_d" "$_n" "mise install"
      break
    fi
  done
  if [ -f "$_d/pnpm-lock.yaml" ]; then
    _pd_run "$_d" "$_n" pnpm-lock.yaml node_modules pnpm install --frozen-lockfile
  elif [ -f "$_d/bun.lock" ] || [ -f "$_d/bun.lockb" ]; then
    _bl=bun.lock; [ -f "$_d/$_bl" ] || _bl=bun.lockb
    _pd_run "$_d" "$_n" "$_bl" node_modules bun install --frozen-lockfile
  elif [ -f "$_d/yarn.lock" ]; then
    if [ -f "$_d/.yarnrc.yml" ]; then _yf=--immutable; else _yf=--frozen-lockfile; fi
    _pd_run "$_d" "$_n" yarn.lock node_modules yarn install "$_yf"
  elif [ -f "$_d/package-lock.json" ]; then
    _pd_run "$_d" "$_n" package-lock.json node_modules npm ci --no-audit --no-fund
  fi
  if [ -f "$_d/uv.lock" ]; then
    _pd_run "$_d" "$_n" uv.lock .venv uv sync --frozen
  elif [ -f "$_d/poetry.lock" ]; then
    _pd_run "$_d" "$_n" poetry.lock .venv poetry install --no-interaction
  fi
  [ -f "$_d/Cargo.lock" ] && _pd_run "$_d" "$_n" Cargo.lock "" cargo fetch --locked
  [ -f "$_d/go.sum" ] && _pd_run "$_d" "$_n" go.sum "" go mod download
  if [ -f "$_d/composer.lock" ]; then
    _pd_run "$_d" "$_n" composer.lock vendor composer install --no-interaction
  fi
  return 0
}

install_project_deps() {
  ensure_dir "$(_pd_logdir)"
  PD_OK=0; PD_FAIL=0; PD_SKIP=0; PD_FAIL_LIST=""
  _skip_paths=""
  if [ "${PROJECT_DEPS_ALL:-}" != 1 ]; then
    _skip_paths=$(repos_third_party_paths)
  fi
  _list=$(mktemp)
  # shellcheck disable=SC2086
  find ${PROJECT_DEPS_ROOTS:-"$HOME/Works" "$HOME/Projects"} -maxdepth "${PROJECT_DEPS_DEPTH:-6}" \
    \( -name node_modules -o -name .git -o -name .venv -o -name venv -o -name vendor -o -name target \
       -o -name .next -o -name dist -o -name build -o -name .cache -o -name 'storage-*' \) -prune \
    -o -type f \( -name pnpm-lock.yaml -o -name package-lock.json -o -name yarn.lock -o -name bun.lock \
       -o -name bun.lockb -o -name uv.lock -o -name poetry.lock -o -name Cargo.lock -o -name go.sum \
       -o -name composer.lock \) -print 2>/dev/null | sed 's#/[^/]*$##' | sort -u >"$_list"
  while IFS= read -r _dir; do
    _rel=${_dir#"$HOME"/}
    _third=
    for _p in $_skip_paths; do
      case "$_rel/" in "$_p"/*) _third=1; break ;; esac
    done
    if [ -n "$_third" ]; then
      log "  $_rel: skip (third-party clone; PROJECT_DEPS_ALL=1 to include)"
      continue
    fi
    _pd_project "$_dir"
  done <"$_list"
  rm -f "$_list"
  log "project-deps: ok=$PD_OK failed=$PD_FAIL skipped=$PD_SKIP (logs: $(_pd_logdir))"
  # Read by finish_tier2 (main.sh): failed=<list> goes into tier2.status and the notification.
  _pds="$(dirname "$(_pd_logdir)")/project-deps.status"
  printf '%s\n' "finished=$(date '+%F %T')" "ok=$PD_OK" "skipped=$PD_SKIP" "failed=${PD_FAIL_LIST# }" >"$_pds"
  if [ -n "$PD_FAIL_LIST" ]; then
    warn "project-deps failed for:$PD_FAIL_LIST (logs: $(_pd_logdir))"
    return 1
  fi
  return 0
}

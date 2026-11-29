# shellcheck shell=sh
# Per-project dependency install (tier 2, after repos/restore/devtools): every project dir under
# ~/Works and ~/Projects with a lockfile gets its installer, so `pnpm test` / `uv run` work right away.
#   pnpm-lock.yaml > bun.lock(b) > yarn.lock > package-lock.json   (one JS installer per dir)
#   uv.lock > poetry.lock   ·   Cargo.lock: cargo fetch   ·   go.sum: go mod download   ·   composer.lock
# Each project has a timeout and its own log (installer + mise output); the run ends with a summary and
# returns non-zero when any project failed (failed=<path: reason; ...> in project-deps.status -> tier-2 notification).
# A project's own problems (lockfile older than package.json, pnpm ignoring unapproved build scripts, a
# global mise tool failing while the project's own tools are present) go to attention=<path: reason; ...>
# and do not fail the module; --frozen-lockfile is never weakened.
# pnpm: when package.json engines.pnpm excludes the installed pnpm major, it runs via `mise exec pnpm@<major>`.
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

# _pd_last logfile : the log text of the most recent run (from its last "====" header).
_pd_last() {
  awk '/^==== /{buf=""} {buf=buf $0 "\n"} END{printf "%s", buf}' "$1" 2>/dev/null
}

# _pd_reason logfile : one short reason for the most recent run recorded in the log.
_pd_reason() {
  _sec=$(_pd_last "$1")
  case $_sec in
    *ERR_PNPM_OUTDATED_LOCKFILE*) echo "lockfile out of date with package.json (regenerate it in the project)"; return ;;
    *ERR_PNPM_UNSUPPORTED_ENGINE*)
      _l=$(printf '%s\n' "$_sec" | sed -n 's/.*\(wanted: .*\)$/pnpm engine mismatch, \1/p' | head -n 1 | cut -c1-110)
      printf '%s\n' "${_l:-unsupported engine (pnpm/node version)}"; return ;;
    *ERR_PNPM_IGNORED_BUILDS*)
      printf 'deps installed, build scripts not approved: %s\n' \
        "$(printf '%s\n' "$_sec" | sed -n 's/.*Ignored build scripts: *//p' | head -n 1 | sed 's/\.$//')"; return ;;
    *"trust downgrade"*)
      _l=$(printf '%s\n' "$_sec" | sed -n 's/^mise ERROR Failed to install \([^ ]*\):[ ].*/\1/p' | head -n 1)
      printf 'global mise tool %s failed (trust policy downgrade)\n' "${_l:-?}"; return ;;
  esac
  _l=$(printf '%s\n' "$_sec" | grep -iE 'ERR[_ O]|error' | tail -n 1 | cut -c1-100)
  printf '%s\n' "${_l:-see log}"
}

_pd_add() { # listvar dir reason : append "path: reason; " once per project
  eval "_cur=\$$1"
  case "$_cur" in *"${2#"$HOME"/}: "*) return ;; esac
  eval "$1=\"\${$1:+\$$1; }\${2#\"\$HOME\"/}: \$3\""
}

# _pd_fail dir name why [attention-reason] : a project's own problem (stale lockfile, unapproved pnpm
# build scripts) is "needs attention", not a module failure; everything else is a failure.
_pd_fail() {
  _lf=$(_pd_log "$1")
  _rs=${4:-$(_pd_reason "$_lf")}
  if [ -n "${4:-}" ] || _pd_last "$_lf" | grep -qE 'ERR_PNPM_OUTDATED_LOCKFILE|ERR_PNPM_IGNORED_BUILDS'; then
    warn "  $2: needs attention ($_rs; log: $_lf)"
    PD_ATTN=$((PD_ATTN + 1))
    _pd_add PD_ATTN_LIST "$1" "$_rs"
    return 0
  fi
  warn "  $2: FAILED ($3; $_rs; log: $_lf)"
  PD_FAIL=$((PD_FAIL + 1))
  _pd_add PD_FAIL_LIST "$1" "$_rs"
}

# _pd_pnpm_pin dir : when package.json engines.pnpm does not allow the installed pnpm's major, print the
# highest allowed major as a mise spec (e.g. pnpm@11); prints nothing when no pin is needed or knowable.
_pd_pnpm_pin() {
  _rng=$(sed -n 's/^[[:space:]]*"pnpm"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$1/package.json" 2>/dev/null | head -n 1)
  case $_rng in ''|*'>'*|*'<'*|*x*|*'*'*) return 0 ;; esac
  _maj=$(printf '%s' "$_rng" | grep -oE '[0-9]+' | sort -un)
  [ -n "$_maj" ] || return 0
  _cur=$(pnpm --version 2>/dev/null | cut -d. -f1)
  for _m in $_maj; do [ "$_m" = "$_cur" ] && return 0; done
  echo "pnpm@$(printf '%s\n' "$_maj" | tail -n 1)"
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
  # Project-local mise tools (e.g. a work repo's .mise.toml pins node); only reached for our own repos.
  for _mt in .mise.toml mise.toml .tool-versions; do
    if [ -f "$_d/$_mt" ] && command -v mise >/dev/null 2>&1; then
      _lf=$(_pd_log "$_d")
      printf '==== %s  %s: mise install --yes (%s)\n' "$(date '+%F %T')" "$_d" "$_mt" >>"$_lf"
      if ! ( cd "$_d" && timeout "${PROJECT_DEPS_TIMEOUT:-600}" mise install --yes ) </dev/null >>"$_lf" 2>&1; then
        # `mise install` also installs the global config's tools: when the project's own tools are all
        # present the failure belongs to a global tool, so report it without failing the module.
        if ( cd "$_d" && mise ls --local 2>/dev/null | grep -q missing ); then
          _pd_fail "$_d" "$_n" "mise install"
        else
          _pd_fail "$_d" "$_n" "mise install" "mise install: $(_pd_reason "$_lf"); project tools present"
        fi
      fi
      break
    fi
  done
  if [ -f "$_d/pnpm-lock.yaml" ]; then
    _pin=$(_pd_pnpm_pin "$_d")
    if [ -n "$_pin" ] && command -v mise >/dev/null 2>&1; then
      _pd_run "$_d" "$_n" pnpm-lock.yaml node_modules mise exec "$_pin" -- pnpm install --frozen-lockfile
    else
      _pd_run "$_d" "$_n" pnpm-lock.yaml node_modules pnpm install --frozen-lockfile
    fi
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
  PD_OK=0; PD_FAIL=0; PD_SKIP=0; PD_ATTN=0; PD_FAIL_LIST=""; PD_ATTN_LIST=""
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
  log "project-deps: ok=$PD_OK failed=$PD_FAIL attention=$PD_ATTN skipped=$PD_SKIP (logs: $(_pd_logdir))"
  # Read by finish_tier2 (main.sh): failed=<list> goes into tier2.status and the notification.
  _pds="$(dirname "$(_pd_logdir)")/project-deps.status"
  printf '%s\n' "finished=$(date '+%F %T')" "ok=$PD_OK" "skipped=$PD_SKIP" "attention=$PD_ATTN_LIST" "failed=$PD_FAIL_LIST" >"$_pds"
  [ -z "$PD_ATTN_LIST" ] || warn "project-deps needs attention: $PD_ATTN_LIST"
  if [ -n "$PD_FAIL_LIST" ]; then
    warn "project-deps failed for: $PD_FAIL_LIST (logs: $(_pd_logdir))"
    return 1
  fi
  return 0
}

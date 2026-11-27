# shellcheck shell=sh
# Fresh-machine restores from the bak (restic) snapshots, split by tier. Only with BACKUP_ADOPT=1
# (bootstrap.sh sets it). Existing files are never overwritten (see `bak adopt`).
#   restore-work (tier 1, foreground)  learnings first, then works: brings back .env files, non-git work
#                                      dirs and unpushed git state, and clones fully pushed repos itself.
#                                      Runs BEFORE `repos`, so `repos` only clones what works did not bring
#                                      back (it skips any dir that already has .git).
#                                      Third-party clones (repos.tsv class fork/ref, Works/OSS/*) are
#                                      deferred via BAK_ADOPT_GIT_DEFER and cloned in tier 2 by `adopt-git`.
#                                      RESTORE_WORKS_BACKGROUND=1 starts works in the background instead.
#   adopt-git    (tier 2)              `bak adopt-git`: clones the repos restore-work deferred (idempotent).
#   restore-rest (tier 2)              browsers (+ keyring, moved in whole) and media, in the background.
#   first-backup (tier 2, after project-deps)  local `bak run` of the finished state (see install_first_backup).
# A foreground `bak adopt` retries itself (BAK_ADOPT_FG_RETRIES, default 3) and writes adopt-<tag>.status, so a failed restore shows
# in `bak status` and is re-run with the same command. Snapshots made inside a VM carry the tag `vm` and are never restored
# (BAK_ADOPT_ALLOW_VM=1 allows them); BAK_RESTORE_HOST still picks another host's snapshots.
# main.sh runs the `backup` module with BACKUP_ADOPT=0; the adopts live here so tier 1 never waits on them.
# Every failure is reported (the module returns non-zero) so it lands in FAIL_LIST / the tier-2 notification.

_bak_bin() {
  _b="$HOME/.local/bin/bak"
  [ -x "$_b" ] || die "bak not linked into ~/.local/bin (module backup)"
  printf '%s\n' "$_b"
}

_restore_wanted() {
  if [ "${DOTFILES_ADOPT:-${BACKUP_ADOPT:-}}" != 1 ]; then
    log "BACKUP_ADOPT!=1: no restore (fresh machine: BACKUP_ADOPT=1, or run: bak adopt <tag>)"
    return 1
  fi
  if ! _backup_configured; then
    warn "backup not configured (no restic password): nothing to restore"
    return 1
  fi
  return 0
}

# Space-separated path globs (relative to $HOME) whose git clones tier 1 skips: repos.tsv fork/ref + Works/OSS/*.
restore_git_defer_globs() {
  _g="Works/OSS/*"
  for _p in $(repos_third_party_paths); do
    case " $_g " in *" $_p "*) ;; *) _g="$_g $_p" ;; esac
  done
  printf '%s\n' "$_g"
}

install_restore_work() {
  _restore_wanted || return 0
  _bak=$(_bak_bin)
  _rfail=0
  log "restore: learnings (foreground)"
  "$_bak" adopt learnings || { warn "adopt learnings failed after retries (bak status; re-run: bak adopt learnings)"; _rfail=1; }
  BAK_ADOPT_GIT_DEFER=${BAK_ADOPT_GIT_DEFER:-$(restore_git_defer_globs)}
  export BAK_ADOPT_GIT_DEFER
  log "restore: deferring third-party clones to tier 2 (adopt-git): $BAK_ADOPT_GIT_DEFER"
  if [ "${RESTORE_WORKS_BACKGROUND:-}" = 1 ]; then
    "$_bak" adopt works --background || { warn "could not start the works restore"; _rfail=1; }
    warn "works is restoring in the background: bak status"
  else
    log "restore: works (foreground: .env files, non-git dirs, unpushed git state)"
    "$_bak" adopt works || { warn "adopt works failed or some .git clones failed (bak status; re-run: bak adopt works / bak adopt-git --all)"; _rfail=1; }
  fi
  [ "$_rfail" -eq 0 ]
}

install_adopt_git() {
  _restore_wanted || return 0
  _bak=$(_bak_bin)
  log "restore: cloning the git repos restore-work deferred (bak adopt-git)"
  "$_bak" adopt-git || { warn "bak adopt-git failed (re-run: bak adopt-git)"; return 1; }
}

install_restore_rest() {
  _restore_wanted || return 0
  _bak=$(_bak_bin)
  _rfail=0
  # Browser profiles + keyring are moved in whole; an existing fresh profile/keyring is moved aside as *.pre-adopt.<ts>.
  BAK_ADOPT_REPLACE_BROWSERS=1 "$_bak" adopt browsers --background || { warn "could not start the browsers restore"; _rfail=1; }
  "$_bak" adopt media --background || { warn "could not start the media restore"; _rfail=1; }
  "$_bak" adopt downloads --background || { warn "could not start the downloads restore"; _rfail=1; }
  "$_bak" adopt home --background || { warn "could not start the home restore"; _rfail=1; }
  # Database dumps: `adopt databases` only stages them under <state>/restored/databases; `bak db-load` then loads each one into
  # its RUNNING container, and only into a database that is missing or verifiably empty (never over data; a failed check = skip).
  "$_bak" adopt databases || { warn "could not restore database dumps (bak adopt databases)"; _rfail=1; }
  "$_bak" db-load || { warn "database load incomplete (bak db-load; dumps stay in <state>/restored/databases)"; _rfail=1; }
  if command -v hindsight-restore-from-bak >/dev/null 2>&1; then
    if docker ps --format '{{.Names}}' 2>/dev/null | grep -q 'hindsight'; then hindsight-restore-from-bak || warn "hindsight restore failed"; else log "Hindsight stack is down; when ready run: hindsight-restore-from-bak"; fi
  fi
  warn "browsers restore in the background: keep browsers closed until 'bak status' shows it done, then log out/in once (keyring)"
  [ "$_rfail" -eq 0 ]
}

# first-backup (tier 2, LAST of the restore steps): snapshot the finished restored state locally so a new PC is not
# "NO SNAPSHOT" until the daily timers fire. LOCAL only (`bak run`): never pushes; the 15-min bak-push timer uploads.
#   Guards (log + return 0): not restored / backup not configured, BACKUP_NO_SYSTEMD (test rigs, CI), a VM opt-out
#   (FIRST_BACKUP_IN_VM=0), tag already has a local run (idempotent), its adopt still running (would snapshot
#   a half-restored tree). browsers/tabs are skipped by bak itself while a browser runs.
#   FIRST_BACKUP_TAGS (default: learnings works history media browsers tabs), FIRST_BACKUP_TIMEOUT (900 s per tag).
# A failed or timed-out tag only warns: the module still succeeds.
install_first_backup() {
  _restore_wanted || return 0
  if [ -n "${BACKUP_NO_SYSTEMD:-}" ]; then
    log "first-backup: BACKUP_NO_SYSTEMD set (test rig / no user manager): skipped"
    return 0
  fi
  if command -v systemd-detect-virt >/dev/null 2>&1 && systemd-detect-virt --quiet; then
    if [ "${FIRST_BACKUP_IN_VM:-}" = 0 ]; then
      log "first-backup: virtual machine: skipped (FIRST_BACKUP_IN_VM=0)"
      return 0
    fi
    log "first-backup: VM: local backups only (push is blocked in VMs; snapshots are tagged vm)"
  fi
  _bak=$(_bak_bin)
  _st=${BAK_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/bak}
  _tmo=${FIRST_BACKUP_TIMEOUT:-900}
  for _t in ${FIRST_BACKUP_TAGS:-learnings works history media browsers tabs}; do
    if [ -s "$_st/last-$_t.ts" ]; then log "first-backup: $_t already has a local run: skipped"; continue; fi
    if [ -r "$_st/adopt-$_t.status" ] && grep -q '^state=\(running\|starting\)' "$_st/adopt-$_t.status"; then
      log "first-backup: $_t restore still running: skipped (the timer will snapshot it)"; continue
    fi
    log "first-backup: bak run $_t (local only, max ${_tmo}s)"
    if command -v timeout >/dev/null 2>&1; then
      timeout -k 30 "$_tmo" "$_bak" run "$_t" || warn "first-backup: $_t failed or timed out (the timer retries; bak status)"
    else
      "$_bak" run "$_t" || warn "first-backup: $_t failed (the timer retries; bak status)"
    fi
  done
  return 0
}

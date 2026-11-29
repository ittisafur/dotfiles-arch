# shellcheck shell=sh
# Named gcloud configurations, one per row of install/gcloud-accounts.tsv and of the private overlay's
# gcloud-accounts.tsv (work/client accounts; skipped when absent). Columns: config account project region zone
# cluster options, tab-separated, '-' = empty. Auth cookies are not restored from backup: log in each account once.
# Switch with gcloud-use NAME or the alias gcloud-<NAME> (gcp-scripts/.local/bin/gcp/gcloud-use.sh).

_gcloud_ensure_config() {
  # _gcloud_ensure_config NAME ACCOUNT PROJECT [REGION] [ZONE]
  _name=$1
  _account=$2
  _project=$3
  _region=${4:-}
  _zone=${5:-}

  if gcloud config configurations describe "$_name" >/dev/null 2>&1; then
    log "gcloud config present: $_name"
  else
    log "creating gcloud config: $_name"
    gcloud config configurations create "$_name" >/dev/null 2>&1 \
      || warn "could not create config $_name"
  fi

  gcloud config configurations activate "$_name" >/dev/null 2>&1 || true
  if [ -n "$_account" ]; then
    gcloud config set account "$_account" >/dev/null 2>&1 || true
  fi
  if [ -n "$_project" ]; then
    gcloud config set project "$_project" >/dev/null 2>&1 || true
  fi
  # Skip GCE metadata probe (hangs ~2 min when metadata.google.internal DNS fails)
  gcloud config set core/check_gce_metadata false >/dev/null 2>&1 || true
  if [ -n "$_region" ]; then
    gcloud config set compute/region "$_region" >/dev/null 2>&1 || true
  fi
  if [ -n "$_zone" ]; then
    gcloud config set compute/zone "$_zone" >/dev/null 2>&1 || true
  fi
}

# _gcloud_rows: data rows of the tracked table, then of the private overlay (comments and blank lines dropped).
_gcloud_rows() {
  for _gf in "$INSTALL_DIR/gcloud-accounts.tsv" "$(private_dir)/gcloud-accounts.tsv"; do
    # `|| :`: a missing or comments-only file must not fail the caller under set -e
    [ -r "$_gf" ] && grep -v -e '^[[:space:]]*#' -e '^[[:space:]]*$' "$_gf" || :
  done
  return 0
}

# _gcloud_login_checklist: one `gcloud auth login` line per distinct account (rows on stdin).
_gcloud_login_checklist() {
  log ""
  log "gcloud configs ready. Authenticate each Google account once (browser):"
  awk -F'\t' '$2 != "-" && $2 != "" { if (!($2 in cfg)) order[++n] = $2; cfg[$2] = cfg[$2] " " $1 }
    END { for (i = 1; i <= n; i++) printf "  gcloud auth login %s    # config:%s\n", order[i], cfg[order[i]] }'
  log "Then switch with: gcloud-use NAME (or the alias gcloud-NAME)"
  log ""
}

install_gcloud() {
  if ! command -v gcloud >/dev/null 2>&1; then
    warn "gcloud missing — install google-cloud-cli (apps module) first"
    return 0
  fi
  _gc_rows=$(_gcloud_rows)
  if [ -z "$_gc_rows" ]; then
    warn "no gcloud configurations listed ($INSTALL_DIR/gcloud-accounts.tsv, $(private_dir)/gcloud-accounts.tsv)"
    return 0
  fi

  _tab=$(printf '\t'); _gc_first=; _gc_accounts=
  while IFS="$_tab" read -r _gc_name _gc_acct _gc_proj _gc_region _gc_zone _gc_rest; do
    case "$_gc_name" in ''|*[!A-Za-z0-9_-]*) warn "skipping gcloud row with an odd config name: $_gc_name"; continue ;; esac
    [ "$_gc_acct" = - ] && _gc_acct=
    [ "$_gc_proj" = - ] && _gc_proj=
    [ "$_gc_region" = - ] && _gc_region=
    [ "$_gc_zone" = - ] && _gc_zone=
    # stdin is the row list: gcloud must neither read it nor stop at an (output-hidden) prompt
    _gcloud_ensure_config "$_gc_name" "$_gc_acct" "$_gc_proj" "$_gc_region" "$_gc_zone" </dev/null
    _gc_first=${_gc_first:-$_gc_name}
    case " $_gc_accounts " in *" $_gc_acct "*) ;; *) [ -z "$_gc_acct" ] || _gc_accounts="$_gc_accounts $_gc_acct" ;; esac
  done <<EOF
$_gc_rows
EOF

  # The first row (the tracked personal configuration) stays active after bootstrap.
  gcloud config configurations activate "$_gc_first" >/dev/null 2>&1 || true

  if [ -t 0 ] && [ -t 1 ] && [ "${FORCE:-0}" != "1" ]; then
    log "interactive: run auth logins now (Ctrl-C to skip)"
    for _gc_acct in $_gc_accounts; do
      gcloud auth login "$_gc_acct" || warn "login skipped/failed: $_gc_acct"
    done
    gcloud config configurations activate "$_gc_first" >/dev/null 2>&1 || true
  else
    printf '%s\n' "$_gc_rows" | _gcloud_login_checklist
  fi

  log "gcloud configurations:"
  gcloud config configurations list 2>/dev/null || true
}

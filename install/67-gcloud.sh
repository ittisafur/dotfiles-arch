# shellcheck shell=sh
# Named gcloud configurations (personal / hrh / rnd / hrh-support).
# Auth cookies are not restored from backup — login each account once.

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
  gcloud config set account "$_account" >/dev/null 2>&1 || true
  gcloud config set project "$_project" >/dev/null 2>&1 || true
  # Skip GCE metadata probe (hangs ~2 min when metadata.google.internal DNS fails)
  gcloud config set core/check_gce_metadata false >/dev/null 2>&1 || true
  if [ -n "$_region" ]; then
    gcloud config set compute/region "$_region" >/dev/null 2>&1 || true
  fi
  if [ -n "$_zone" ]; then
    gcloud config set compute/zone "$_zone" >/dev/null 2>&1 || true
  fi
}

_gcloud_login_checklist() {
  cat <<'EOF'

gcloud configs ready. Authenticate each Google account once (browser):

  gcloud auth login ittisafur@gmail.com
  gcloud config configurations activate personal

  gcloud auth login ittisafur@1234homereadinghelper.org
  gcloud config configurations activate hrh

  gcloud auth login support@1234homereadinghelper.org
  gcloud config configurations activate gcloud-rnd
  # same account also covers: gcloud config configurations activate gcloud-hrh-support

Then switch with aliases: gcloud-personal | gcloud-hrh | gcloud-rnd | gcloud-hrh-support

EOF
}

install_gcloud() {
  if ! command -v gcloud >/dev/null 2>&1; then
    warn "gcloud missing — install google-cloud-cli (apps module) first"
    return 0
  fi

  # From recovery backup ~/.config/gcloud/configurations/
  _gcloud_ensure_config personal \
    "ittisafur@gmail.com" "ittisafurdotcom"
  _gcloud_ensure_config hrh \
    "ittisafur@1234homereadinghelper.org" "focal-slice-442417-n1" "" "us-central1-a"
  _gcloud_ensure_config gcloud-rnd \
    "support@1234homereadinghelper.org" "research-n-develop504720-f5" "us-central1"
  _gcloud_ensure_config gcloud-hrh-support \
    "support@1234homereadinghelper.org" "letters-app-445622" "us-central1"

  # Leave personal as a sensible default after bootstrap
  gcloud config configurations activate personal >/dev/null 2>&1 || true

  if [ -t 0 ] && [ -t 1 ] && [ "${FORCE:-0}" != "1" ]; then
    log "interactive: run auth logins now (Ctrl-C to skip)"
    gcloud auth login "ittisafur@gmail.com" || warn "login skipped/failed: ittisafur@gmail.com"
    gcloud auth login "ittisafur@1234homereadinghelper.org" || warn "login skipped/failed: ittisafur@1234homereadinghelper.org"
    gcloud auth login "support@1234homereadinghelper.org" || warn "login skipped/failed: support@1234homereadinghelper.org"
    gcloud config configurations activate personal >/dev/null 2>&1 || true
  else
    _gcloud_login_checklist
  fi

  log "gcloud configurations:"
  gcloud config configurations list 2>/dev/null || true
}

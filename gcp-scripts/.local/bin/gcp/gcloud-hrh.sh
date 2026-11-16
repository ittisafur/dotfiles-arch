#!/bin/bash

# gcloud-hrh.sh - Switch to HRH staging configuration and get kubectl context
# Sourced into the interactive shell (via alias). Never use `set -e` here.

if [[ -o errexit ]] 2>/dev/null; then
  _GCP_SAVE_ERREXIT=1
else
  _GCP_SAVE_ERREXIT=0
fi
set +e

# Not on GCE: skip metadata.google.internal probe (hangs ~2 min on some DNS/hotspots)
export CLOUDSDK_CORE_CHECK_GCE_METADATA=false

CONFIG_NAME="hrh"
CLUSTER_NAME="home-reading-helper"
ZONE="us-central1-a"
ACCOUNT="ittisafur@1234homereadinghelper.org"

echo "🔄 Switching to gcloud configuration: ${CONFIG_NAME}"
gcloud config configurations activate "${CONFIG_NAME}"
_rc=$?
if (( _rc != 0 )); then
  echo "❌ Failed to activate configuration ${CONFIG_NAME}"
  (( _GCP_SAVE_ERREXIT )) && set -e
  unset _GCP_SAVE_ERREXIT
  return 1 2>/dev/null || exit 1
fi

# Keep stderr visible so reauth password / browser prompts are not hidden
if ! gcloud auth print-access-token >/dev/null; then
  echo "❌ gcloud auth for ${ACCOUNT} is expired / needs reauth."
  echo "   Opening login (password / browser)…"
  gcloud auth login "${ACCOUNT}"
  if ! gcloud auth print-access-token >/dev/null; then
    echo "❌ Still not authenticated after login. Fix auth, then retry gcloud-hrh."
    (( _GCP_SAVE_ERREXIT )) && set -e
    unset _GCP_SAVE_ERREXIT
    return 1 2>/dev/null || exit 1
  fi
fi

echo ""
echo "🔐 Getting kubectl credentials for cluster: ${CLUSTER_NAME}"
gcloud container clusters get-credentials "${CLUSTER_NAME}" --zone="${ZONE}"
_rc=$?
if (( _rc != 0 )); then
  echo "❌ get-credentials failed (exit ${_rc})."
  echo "   Try: gcloud auth login ${ACCOUNT} && gcloud-hrh"
  (( _GCP_SAVE_ERREXIT )) && set -e
  unset _GCP_SAVE_ERREXIT
  return 1 2>/dev/null || exit 1
fi

echo ""
echo "✅ Configuration switched and credentials obtained!"
echo ""
echo "📊 Current context:"
kubectl config current-context
echo ""
echo "🌐 Active gcloud account:"
gcloud config get-value account 2>/dev/null
echo ""
echo "Tip: pods may not be in default ns — try: kubectl get pods -A"

if (( _GCP_SAVE_ERREXIT )); then
  set -e
fi
unset _GCP_SAVE_ERREXIT

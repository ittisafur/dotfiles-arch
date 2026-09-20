#!/bin/bash

# gcloud-hrh.sh - Switch to HRH staging configuration and get kubectl context
# This script switches to the HRH configuration and authenticates with kubectl
# for the home-reading-helper GKE cluster (staging).
#
# NOTE: This script is sourced into the interactive shell (via alias).
# Never use `set -e` here — it enables errexit in the parent shell and can
# close the terminal when the prompt (e.g. Spaceship) runs a failing command.

# Preserve errexit state across sourcing
if [[ -o errexit ]] 2>/dev/null; then
  _GCP_SAVE_ERREXIT=1
else
  _GCP_SAVE_ERREXIT=0
fi
set +e

CONFIG_NAME="hrh"
CLUSTER_NAME="home-reading-helper"
ZONE="us-central1-a"

echo "🔄 Switching to gcloud configuration: ${CONFIG_NAME}"
gcloud config configurations activate "${CONFIG_NAME}"

echo ""
echo "🔐 Getting kubectl credentials for cluster: ${CLUSTER_NAME}"
gcloud container clusters get-credentials "${CLUSTER_NAME}" --zone="${ZONE}"

echo ""
echo "✅ Configuration switched and credentials obtained!"
echo ""
echo "📊 Current context:"
kubectl config current-context
echo ""
echo "🌐 Active gcloud account:"
gcloud config get-value account 2>/dev/null

if (( _GCP_SAVE_ERREXIT )); then
  set -e
fi
unset _GCP_SAVE_ERREXIT

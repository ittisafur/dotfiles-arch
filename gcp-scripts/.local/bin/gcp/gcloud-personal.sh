#!/bin/bash

# gcloud-personal.sh - Switch to personal (ittisafur@gmail.com) configuration
# Sourced into the interactive shell via alias — never use `set -e` here.

if [[ -o errexit ]] 2>/dev/null; then
  _GCP_SAVE_ERREXIT=1
else
  _GCP_SAVE_ERREXIT=0
fi
set +e

# Not on GCE: skip metadata.google.internal probe (hangs ~2 min on some DNS/hotspots)
export CLOUDSDK_CORE_CHECK_GCE_METADATA=false

CONFIG_NAME="personal"
PROJECT_ID="ittisafurdotcom"

echo "🔄 Switching to gcloud configuration: ${CONFIG_NAME}"
gcloud config configurations activate "${CONFIG_NAME}"

echo "📋 Setting project: ${PROJECT_ID}"
gcloud config set project "${PROJECT_ID}"

echo ""
echo "✅ Configuration switched!"
echo ""
echo "🌐 Active gcloud account:"
gcloud config get-value account 2>/dev/null
echo "📦 Project: $(gcloud config get-value project 2>/dev/null)"

if (( _GCP_SAVE_ERREXIT )); then
  set -e
fi
unset _GCP_SAVE_ERREXIT

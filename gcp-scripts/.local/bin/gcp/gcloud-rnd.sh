#!/bin/bash

# GCP Configuration Helper Script for Research & Development
# Activates gcloud config and syncs ADC quota project for Vertex AI / Agent platform

# Not on GCE: skip metadata.google.internal probe (hangs ~2 min on some DNS/hotspots)
export CLOUDSDK_CORE_CHECK_GCE_METADATA=false

CONFIG_NAME="gcloud-rnd"
PROJECT_ID="research-n-develop504720-f5"
REGION="us-central1"

echo "🔄 Activating gcloud configuration: ${CONFIG_NAME}"
gcloud config configurations activate "${CONFIG_NAME}"

echo "📋 Setting project: ${PROJECT_ID}"
gcloud config set project "${PROJECT_ID}"

echo "🌍 Setting region: ${REGION}"
gcloud config set compute/region "${REGION}"

echo "🔐 Syncing ADC quota project"
gcloud auth application-default set-quota-project "${PROJECT_ID}"

export GOOGLE_CLOUD_PROJECT="${PROJECT_ID}"
export GOOGLE_APPLICATION_CREDENTIALS="${HOME}/.config/gcloud/application_default_credentials.json"

echo "✅ Configuration complete!"
echo ""
echo "Current gcloud config:"
gcloud config list --format="value(core.account, core.project)"
echo ""
echo "ADC quota project: ${PROJECT_ID}"

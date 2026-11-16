#!/bin/bash

# GCP Configuration Helper Script for HRH Support
# This script activates the correct gcloud configuration for letters-app APIs

# Not on GCE: skip metadata.google.internal probe (hangs ~2 min on some DNS/hotspots)
export CLOUDSDK_CORE_CHECK_GCE_METADATA=false

PROJECT_ID="letters-app-445622"
REGION="us-central1"
CONFIG_NAME="gcloud-hrh-support"

echo "🔄 Activating gcloud configuration: ${CONFIG_NAME}"
gcloud config configurations activate ${CONFIG_NAME}

echo "📋 Setting project: ${PROJECT_ID}"
gcloud config set project ${PROJECT_ID}

echo "🌍 Setting region: ${REGION}"
gcloud config set compute/region ${REGION}

echo "✅ Configuration complete!"
echo ""
echo "Current gcloud config:"
gcloud config list --format="value(core.account, core.project)"
echo ""
echo "Cluster: N/A (API-only project)"

#!/bin/bash

# GCP Configuration Helper Script for HRH Support
# This script activates the correct gcloud configuration and sets up kubectl context

PROJECT_ID="letters-app-445622"
CLUSTER_NAME="fastapi-cluster"
REGION="us-central1"
CONFIG_NAME="gcloud-hrh-support"

echo "🔄 Activating gcloud configuration: ${CONFIG_NAME}"
gcloud config configurations activate ${CONFIG_NAME}

echo "📋 Setting project: ${PROJECT_ID}"
gcloud config set project ${PROJECT_ID}

echo "🌍 Setting region: ${REGION}"
gcloud config set compute/region ${REGION}

echo "🔐 Getting cluster credentials for: ${CLUSTER_NAME}"
gcloud container clusters get-credentials ${CLUSTER_NAME} --region=${REGION}

echo "✅ Configuration complete!"
echo ""
echo "Current gcloud config:"
gcloud config list --format="value(core.account, core.project)"
echo ""
echo "Current kubectl context:"
kubectl config current-context

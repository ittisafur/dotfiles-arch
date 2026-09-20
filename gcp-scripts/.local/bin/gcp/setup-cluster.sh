#!/bin/bash

# GKE Cluster Setup Script for letters-app-445622
# This script creates GKE cluster and supporting infrastructure

set -e

PROJECT_ID="letters-app-445622"
CLUSTER_NAME="fastapi-cluster"
REGION="us-central1"
ZONE="${REGION}-a"

echo "Setting up GKE cluster for project: ${PROJECT_ID}"
echo "================================================"

# Set project
gcloud config set project ${PROJECT_ID}

# Enable required APIs
echo "Enabling required APIs..."
gcloud services enable container.googleapis.com
gcloud services enable compute.googleapis.com
gcloud services enable iam.googleapis.com
gcloud services enable monitoring.googleapis.com
gcloud services enable logging.googleapis.com

# Create GKE Autopilot cluster
echo "Creating GKE Autopilot cluster..."
gcloud container clusters create ${CLUSTER_NAME} \
    --project=${PROJECT_ID} \
    --location=${REGION} \
    --network=default \
    --subnetwork=default \
    --cluster-version=latest \
    --enable-autoscaling \
    --max-nodes=10 \
    --min-nodes=3 \
    --num-nodes=3 \
    --machine-type=e2-medium \
    --image-type=cos_containerd \
    --disk-type=pd-standard \
    --disk-size=100GB \
    --enable-cloud-logging \
    --enable-cloud-monitoring \
    --enable-ip-alias \
    --enable-private-nodes \
    --enable-master-authorized-networks \
    --master-ipv-4-cidr=172.16.0.0/28 \
    --enable-autorepair \
    --enable-autoupgrade \
    --maintenance-window=start="2024-01-01T00:00:00Z",end="2024-01-02T06:00:00Z"

echo "Cluster created successfully!"

# Get cluster credentials
echo "Getting cluster credentials..."
gcloud container clusters get-credentials ${CLUSTER_NAME} \
    --project=${PROJECT_ID} \
    --location=${REGION}

# Create namespaces
echo "Creating namespaces..."
kubectl create namespace cert-manager --dry-run=client -o yaml | kubectl apply -f -
kubectl create namespace ingress-nginx --dry-run=client -o yaml | kubectl apply -f -

echo "Cluster setup complete!"
echo "Next steps:"
echo "1. Deploy applications"
echo "2. Configure ingress"
echo "3. Set up monitoring and alerting"

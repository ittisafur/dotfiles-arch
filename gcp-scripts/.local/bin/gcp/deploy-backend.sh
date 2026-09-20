#!/bin/bash

# Deployment Script for Backend Application
# This script deploys backend service to GKE

set -e

PROJECT_ID="letters-app-445622"
CLUSTER_NAME="fastapi-cluster"
REGION="us-central1"
SOURCE_PROJECT_ID="focal-slice-442417-n1"
IMAGE_NAME="home-reader-backend"

echo "Deploying Backend Application..."
echo "=============================="

# Get cluster credentials
gcloud container clusters get-credentials ${CLUSTER_NAME} \
    --project=${PROJECT_ID} \
    --location=${REGION}

# Create namespace
kubectl create namespace default --dry-run=client -o yaml | kubectl apply -f -

# Create secrets (WARNING: Update these values!)
echo "Creating secrets..."
kubectl create secret generic backend-secrets \
    --from-literal=DB_HOST='your_db_host' \
    --from-literal=DB_USER='your_db_user' \
    --from-literal=DB_PASSWORD='your_db_password' \
    --from-literal=DB_NAME='your_db_name' \
    --from-literal=BREVO_API_KEY='your_brevo_api_key' \
    --from-literal=BREVO_DEFAULT_LIST_ID='your_brevo_list_id' \
    --from-literal=BREVO_SENDER_EMAIL='your_brevo_email' \
    --from-literal=GOOGLE_PLACES_API_KEY='your_google_places_key' \
    --from-literal=PLIVO_AUTH_ID='your_plivo_auth_id' \
    --from-literal=PLIVO_AUTH_TOKEN='your_plivo_auth_token' \
    --from-literal=PLIVO_PHLO_ID='your_plivo_phlo_id' \
    --from-literal=PLIVO_PHLO_URL='your_plivo_phlo_url' \
    --from-literal=PLIVO_SENDER_NUMBER='your_plivo_sender' \
    --from-literal=JWT_SECRET='your_jwt_secret' \
    --from-literal=BASE_URL='your_base_url' \
    --from-literal=BACKEND_URL='your_backend_url' \
    --dry-run=client -o yaml | kubectl apply -f -

# Create deployment
echo "Creating deployment..."
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: backend
  namespace: default
spec:
  replicas: 3
  selector:
    matchLabels:
      app: backend
  strategy:
    rollingUpdate:
      maxSurge: 25%
      maxUnavailable: 25%
    type: RollingUpdate
  template:
    metadata:
      labels:
        app: backend
    spec:
      containers:
      - name: backend
        image: gcr.io/${SOURCE_PROJECT_ID}/${IMAGE_NAME}:latest
        imagePullPolicy: Always
        env:
        - name: DB_HOST
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: DB_HOST
        - name: DB_USER
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: DB_USER
        - name: DB_PASSWORD
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: DB_PASSWORD
        - name: DB_NAME
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: DB_NAME
        - name: BREVO_API_KEY
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: BREVO_API_KEY
        - name: BREVO_DEFAULT_LIST_ID
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: BREVO_DEFAULT_LIST_ID
        - name: BREVO_SENDER_EMAIL
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: BREVO_SENDER_EMAIL
        - name: GOOGLE_PLACES_API_KEY
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: GOOGLE_PLACES_API_KEY
        - name: PLIVO_AUTH_ID
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: PLIVO_AUTH_ID
        - name: PLIVO_AUTH_TOKEN
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: PLIVO_AUTH_TOKEN
        - name: PLIVO_PHLO_ID
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: PLIVO_PHLO_ID
        - name: PLIVO_PHLO_URL
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: PLIVO_PHLO_URL
        - name: PLIVO_SENDER_NUMBER
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: PLIVO_SENDER_NUMBER
        - name: JWT_SECRET
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: JWT_SECRET
        - name: BASE_URL
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: BASE_URL
        - name: BACKEND_URL
          valueFrom:
            secretKeyRef:
              name: backend-secrets
              key: BACKEND_URL
        resources:
          requests:
            memory: "512Mi"
            cpu: "500m"
          limits:
            memory: "1Gi"
            cpu: "1000m"
        livenessProbe:
          httpGet:
            path: /health
            port: 8000
          initialDelaySeconds: 30
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /ready
            port: 8000
          initialDelaySeconds: 5
          periodSeconds: 5
EOF

echo "Waiting for deployment to be ready..."
kubectl rollout status deployment/backend -n default --timeout=300s

echo "Deployment complete!"
echo "=================="
kubectl get pods -n default -l app=backend

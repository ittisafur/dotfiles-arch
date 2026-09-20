#!/bin/bash

# Deployment Script for FastAPI Letters App
# This script deploys the FastAPI application to GKE

set -e

PROJECT_ID="letters-app-445622"
CLUSTER_NAME="fastapi-cluster"
REGION="us-central1"
IMAGE_NAME="fastapi-app"

echo "Deploying FastAPI Letters Application..."
echo "===================================="

# Get cluster credentials
gcloud container clusters get-credentials ${CLUSTER_NAME} \
    --project=${PROJECT_ID} \
    --location=${REGION}

# Build and push Docker image
echo "Building Docker image..."
docker build -t gcr.io/${PROJECT_ID}/${IMAGE_NAME}:latest .

echo "Pushing image to GCR..."
docker push gcr.io/${PROJECT_ID}/${IMAGE_NAME}:latest

# Create namespace
kubectl create namespace default --dry-run=client -o yaml | kubectl apply -f -

# Create secrets (WARNING: Update these values!)
echo "Creating secrets..."
kubectl create secret generic db-credentials \
    --from-literal=db_user='your_db_user' \
    --from-literal=db_password='your_db_password' \
    --from-literal=db_host='your_db_host' \
    --from-literal=db_name='your_db_name' \
    --dry-run=client -o yaml | kubectl apply -f -

# Create deployment
echo "Creating deployment..."
cat <<EOF | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
metadata:
  name: fastapi-app
  namespace: default
spec:
  replicas: 2
  selector:
    matchLabels:
      app: fastapi-app
  strategy:
    rollingUpdate:
      maxSurge: 25%
      maxUnavailable: 25%
    type: RollingUpdate
  template:
    metadata:
      labels:
        app: fastapi-app
    spec:
      containers:
      - name: fastapi-app
        image: gcr.io/${PROJECT_ID}/${IMAGE_NAME}:latest
        imagePullPolicy: Always
        ports:
        - containerPort: 80
          protocol: TCP
        env:
        - name: DB_USER
          valueFrom:
            secretKeyRef:
              name: db-credentials
              key: db_user
        - name: DB_PASSWORD
          valueFrom:
            secretKeyRef:
              name: db-credentials
              key: db_password
        - name: DB_HOST
          valueFrom:
            secretKeyRef:
              name: db-credentials
              key: db_host
        - name: DB_NAME
          valueFrom:
            secretKeyRef:
              name: db-credentials
              key: db_name
        resources:
          requests:
            memory: "256Mi"
            cpu: "250m"
          limits:
            memory: "512Mi"
            cpu: "500m"
        livenessProbe:
          httpGet:
            path: /health
            port: 80
          initialDelaySeconds: 30
          periodSeconds: 10
        readinessProbe:
          httpGet:
            path: /ready
            port: 80
          initialDelaySeconds: 5
          periodSeconds: 5
EOF

# Create service
echo "Creating service..."
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Service
metadata:
  name: fastapi-app-service
  namespace: default
  annotations:
    cloud.google.com/neg: '{"ingress":true}'
spec:
  type: LoadBalancer
  selector:
    app: fastapi-app
  ports:
  - port: 80
    targetPort: 80
    protocol: TCP
  sessionAffinity: ClientIP
  sessionAffinityConfig:
    clientIP:
      timeoutSeconds: 10800
EOF

echo "Waiting for deployment to be ready..."
kubectl rollout status deployment/fastapi-app -n default --timeout=300s

echo "Deployment complete!"
echo "=================="
echo "Service URL: $(kubectl get svc fastapi-app-service -n default -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"

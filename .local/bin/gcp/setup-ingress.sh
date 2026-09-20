#!/bin/bash

# Ingress Setup Script
# This script sets up NGINX ingress controller and ingress rules

set -e

PROJECT_ID="letters-app-445622"
CLUSTER_NAME="fastapi-cluster"
REGION="us-central1"

echo "Setting up Ingress..."
echo "===================="

# Get cluster credentials
gcloud container clusters get-credentials ${CLUSTER_NAME} \
    --project=${PROJECT_ID} \
    --location=${REGION}

# Add Helm repository
echo "Adding Helm repositories..."
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
helm repo update

# Install NGINX ingress controller
echo "Installing NGINX ingress controller..."
helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx \
    --namespace ingress-nginx \
    --create-namespace \
    --set controller.service.type=LoadBalancer \
    --set controller.service.annotations."cloud\.google\.com/neg"='{"ingress":true}' \
    --set controller.publishService.enabled=true \
    --set controller.publishService.pathOverride="ingress-nginx/controller"

# Wait for ingress controller
echo "Waiting for ingress controller to be ready..."
kubectl wait --namespace ingress-nginx \
    --for=condition=ready pod \
    --selector=app.kubernetes.io/component=controller \
    --timeout=300s

# Create service for backend
cat <<EOF | kubectl apply -f -
apiVersion: v1
kind: Service
metadata:
  name: homereading-service
  namespace: default
spec:
  type: ClusterIP
  selector:
    app: backend
  ports:
  - port: 80
    targetPort: 8000
    protocol: TCP
EOF

# Create ingress rule
cat <<EOF | kubectl apply -f -
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: staging-ingress
  namespace: default
  annotations:
    cert-manager.io/cluster-issuer: letsencrypt
spec:
  rules:
  - host: staging.1234homereadinghelper.org
    http:
      paths:
      - path: /
        pathType: Prefix
        backend:
          service:
            name: homereading-service
            port:
              number: 80
  tls:
  - hosts:
    - staging.1234homereadinghelper.org
    secretName: homereading-tls
EOF

echo "Ingress setup complete!"
echo "====================="
echo "Ingress Controller IP: $(kubectl get svc ingress-nginx-controller -n ingress-nginx -o jsonpath='{.status.loadBalancer.ingress[0].ip}')"
echo "Ingress Domain: staging.1234homereadinghelper.org"

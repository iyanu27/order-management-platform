#!/usr/bin/env bash
# First-time deploy of the storefront to kind: DB secret, app manifests, wait for health.
# Subsequent releases go through scripts/release.sh (canary), not this script.
source "$(dirname "$0")/lib.sh"
require kubectl openssl
require_kind_context

kubectl apply -f "$REPO_ROOT/k8s/base/namespace.yaml"

# Database credentials are generated once per cluster and never written to the repo.
if ! kubectl get secret storefront-db -n "$NAMESPACE" >/dev/null 2>&1; then
  log "Creating database secret"
  password="$(openssl rand -hex 24)"
  kubectl create secret generic storefront-db -n "$NAMESPACE" \
    --from-literal=POSTGRES_DB=storefront \
    --from-literal=POSTGRES_USER=storefront \
    --from-literal=POSTGRES_PASSWORD="$password" \
    --from-literal=DATABASE_URL="postgresql://storefront:${password}@postgres:5432/storefront?schema=public"
else
  ok "Database secret already exists"
fi

log "Applying k8s/overlays/kind"
kubectl apply -k "$REPO_ROOT/k8s/overlays/kind"

log "Waiting for the Gateway to be programmed by Envoy Gateway"
kubectl wait --for=condition=Programmed gateway/storefront -n "$NAMESPACE" --timeout=180s
log "Waiting for PostgreSQL"
kubectl rollout status statefulset/postgres -n "$NAMESPACE" --timeout=180s
log "Waiting for the API rollout"
kubectl argo rollouts status storefront-api -n "$NAMESPACE" --timeout 300s
log "Waiting for the web deployment"
kubectl rollout status deployment/storefront-web -n "$NAMESPACE" --timeout=180s
kubectl rollout status deployment/loadgen -n "$NAMESPACE" --timeout=120s

ok "Storefront is up: http://localhost:8080"
curl -fsS http://localhost:8080/api/version && echo

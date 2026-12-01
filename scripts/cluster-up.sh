#!/usr/bin/env bash
# Create the local kind cluster (1 control plane + 2 workers, host ports 80/443).
source "$(dirname "$0")/lib.sh"
require kind kubectl docker

if kind get clusters 2>/dev/null | grep -qx "$CLUSTER_NAME"; then
  ok "kind cluster '$CLUSTER_NAME' already exists"
else
  log "Creating kind cluster '$CLUSTER_NAME'"
  kind create cluster --config "$REPO_ROOT/kind-config.yaml" --wait 120s
fi

kubectl config use-context "kind-${CLUSTER_NAME}" >/dev/null
kubectl wait --for=condition=Ready nodes --all --timeout=180s
kubectl get nodes -o wide

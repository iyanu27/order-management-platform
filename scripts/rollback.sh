#!/usr/bin/env bash
# Point the rollout back at a known-good version after an aborted canary.
# Because that version is already the stable ReplicaSet, Argo Rollouts returns to
# Healthy immediately without running another canary.
#   ./scripts/rollback.sh v2.0.0
source "$(dirname "$0")/lib.sh"
require kubectl kubectl-argo-rollouts
require_kind_context

VERSION="${1:?usage: rollback.sh VERSION}"
kubectl patch rollout storefront-api -n "$NAMESPACE" --type json -p "$(cat <<EOF
[
  {"op": "replace", "path": "/spec/template/spec/containers/0/image", "value": "storefront-api:$VERSION"},
  {"op": "replace", "path": "/spec/template/spec/initContainers/0/image", "value": "storefront-api:$VERSION"},
  {"op": "test", "path": "/spec/template/spec/containers/0/env/0/name", "value": "APP_VERSION"},
  {"op": "replace", "path": "/spec/template/spec/containers/0/env/0/value", "value": "$VERSION"},
  {"op": "test", "path": "/spec/template/spec/containers/0/env/1/name", "value": "FAIL_MODE"},
  {"op": "replace", "path": "/spec/template/spec/containers/0/env/1/value", "value": "none"}
]
EOF
)"
kubectl set image deployment/storefront-web -n "$NAMESPACE" "web=storefront-web:$VERSION" >/dev/null
kubectl argo rollouts status storefront-api -n "$NAMESPACE" --timeout 5m
ok "Rollout is Healthy on $VERSION"

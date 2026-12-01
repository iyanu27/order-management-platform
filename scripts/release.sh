#!/usr/bin/env bash
# Ship a new API version through the canary and report whether it was promoted or aborted.
#   ./scripts/release.sh v2.0.0            # healthy release -> promoted
#   ./scripts/release.sh v3.0.0 partial    # 30% of API calls fail -> aborted by analysis
#   ./scripts/release.sh v3.0.0 slow       # +1.2s latency -> aborted by the p95 gate
# FAIL_MODE: none | error | partial | slow (see backend/src/config.ts)
# Exit code: 0 if promoted, 1 if aborted/degraded.
source "$(dirname "$0")/lib.sh"
require kubectl kubectl-argo-rollouts
require_kind_context

VERSION="${1:?usage: release.sh VERSION [FAIL_MODE]}"
FAIL_MODE="${2:-none}"
ROLLOUT=storefront-api

"$REPO_ROOT/scripts/build-images.sh" "$VERSION"

log "Releasing $ROLLOUT $VERSION (FAIL_MODE=$FAIL_MODE)"
# JSON patch with `test` guards so a reordered env list fails loudly instead of
# silently writing the wrong variable.
kubectl patch rollout "$ROLLOUT" -n "$NAMESPACE" --type json -p "$(cat <<EOF
[
  {"op": "replace", "path": "/spec/template/spec/containers/0/image", "value": "storefront-api:$VERSION"},
  {"op": "replace", "path": "/spec/template/spec/initContainers/0/image", "value": "storefront-api:$VERSION"},
  {"op": "test", "path": "/spec/template/spec/containers/0/env/0/name", "value": "APP_VERSION"},
  {"op": "replace", "path": "/spec/template/spec/containers/0/env/0/value", "value": "$VERSION"},
  {"op": "test", "path": "/spec/template/spec/containers/0/env/1/name", "value": "FAIL_MODE"},
  {"op": "replace", "path": "/spec/template/spec/containers/0/env/1/value", "value": "$FAIL_MODE"}
]
EOF
)"

# The SPA ships with the same version so the footer and images stay in step.
kubectl set image deployment/storefront-web -n "$NAMESPACE" "web=storefront-web:$VERSION" >/dev/null

log "Watching the canary (10% → analysis → 50% → analysis → 100%)"
log "Live view: kubectl argo rollouts get rollout $ROLLOUT -n $NAMESPACE --watch"
if kubectl argo rollouts status "$ROLLOUT" -n "$NAMESPACE" --timeout 15m; then
  ok "$VERSION promoted to stable"
  result=0
else
  printf '\033[1;31m✗\033[0m %s\n' "$VERSION was not promoted. Stable version keeps serving traffic."
  result=1
fi

kubectl argo rollouts get rollout "$ROLLOUT" -n "$NAMESPACE" --no-color | head -40
exit "$result"

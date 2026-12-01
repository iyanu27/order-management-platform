#!/usr/bin/env bash
# Pull every image the platform charts and app manifests use on the host, then
# side-load them into the kind nodes.
#
# Why: on some Docker Desktop/OrbStack setups, large layer downloads stall inside the
# kind node network (pods hang in ContainerCreating on "Pulling image"), while the
# same pull on the host takes seconds. Preloading also makes cluster re-creates faster.
source "$(dirname "$0")/lib.sh"
require helm kind docker kubectl

# Chart versions come from install-addons.sh so the two never drift.
eval "$(grep -E '^(KPS|ENVOY_GATEWAY|ARGO_ROLLOUTS)_VERSION=' "$REPO_ROOT/scripts/install-addons.sh")"
PLATFORM="$REPO_ROOT/k8s/platform"

# Rendered manifests include the Prometheus CR image and the operator's
# --prometheus-config-reloader flag, so the operator-launched pods are covered too.
images=$(
  {
    helm template monitoring prometheus-community/kube-prometheus-stack --version "$KPS_VERSION" \
      -n monitoring -f "$PLATFORM/kube-prometheus-stack-values.yaml"
    helm template eg oci://docker.io/envoyproxy/gateway-helm --version "$ENVOY_GATEWAY_VERSION" \
      -n envoy-gateway-system
    cat "$PLATFORM/gateway-${TARGET}.yaml" # Envoy proxy image pinned in the EnvoyProxy resource
    helm template argo-rollouts argo/argo-rollouts --version "$ARGO_ROLLOUTS_VERSION" \
      -n argo-rollouts -f "$PLATFORM/argo-rollouts-values.yaml"
    kubectl kustomize "$REPO_ROOT/k8s/overlays/kind"
  } | grep -oE '(image: *"?[^" ]+|config-reloader=[^ "]+)' |
    sed -E 's/^(image: *"?|config-reloader=)//' |
    grep -vE '^storefront-|bats/bats' | sort -u
)

platform="linux/$(docker version --format '{{.Server.Arch}}')"
archive="$(mktemp -t kind-preload).tar"
trap 'rm -f "$archive"' EXIT

log "Preloading $(printf '%s\n' "$images" | wc -l | tr -d ' ') images into kind ($platform)"
PULL_TIMEOUT="${PULL_TIMEOUT:-300}"
PULL_ATTEMPTS="${PULL_ATTEMPTS:-3}"
timeout_cmd=""
command -v timeout >/dev/null && timeout_cmd="timeout $PULL_TIMEOUT"
command -v gtimeout >/dev/null && timeout_cmd="gtimeout $PULL_TIMEOUT"

pull() {
  local attempt
  for attempt in $(seq 1 "$PULL_ATTEMPTS"); do
    # shellcheck disable=SC2086 # timeout_cmd is intentionally word-split
    $timeout_cmd docker pull -q --platform "$platform" "$1" >/dev/null && return 0
    printf '    pull attempt %s/%s failed or timed out after %ss\n' "$attempt" "$PULL_ATTEMPTS" "$PULL_TIMEOUT"
  done
  die "could not pull $1 (registry slow or unreachable; see TROUBLESHOOTING.md)"
}

skipped=0
while read -r ref; do
  printf '  %s\n' "$ref"
  pull "$ref"
  # Save only the native platform: with Docker's containerd image store, a plain
  # `kind load docker-image` exports a multi-arch index whose other platforms were
  # never downloaded, and the import fails with "content digest ... not found".
  # Best effort: if an image can't be exported (some local image stores refuse), the
  # node simply pulls it itself when a pod needs it.
  if docker save --platform "$platform" -o "$archive" "$ref" 2>/dev/null &&
    kind load image-archive "$archive" --name "$CLUSTER_NAME" >/dev/null 2>&1; then
    :
  else
    printf '    could not side-load; nodes will pull it directly\n'
    skipped=$((skipped + 1))
  fi
done <<<"$images"
ok "Images preloaded ($skipped left for the nodes to pull)"

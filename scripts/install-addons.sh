#!/usr/bin/env bash
# Install the platform add-ons with pinned versions:
#   kube-prometheus-stack (Prometheus + Grafana), Envoy Gateway (Gateway API),
#   Argo Rollouts + its Gateway API traffic-router plugin.
# TARGET=kind (default) or TARGET=eks selects k8s/platform/gateway-<target>.yaml.
source "$(dirname "$0")/lib.sh"
require helm kubectl

KPS_VERSION="94.3.0"             # kube-prometheus-stack
ENVOY_GATEWAY_VERSION="1.10.0"   # Envoy Gateway (bundles Gateway API CRDs v1.6.1)
ARGO_ROLLOUTS_VERSION="2.43.12"  # Argo Rollouts controller v1.10.2
GATEWAYAPI_PLUGIN_VERSION="v0.18.0"
# sha256 of gatewayapi-plugin-linux-<arch> from the plugin's GitHub release.
# shellcheck disable=SC2034 # read indirectly via ${!sha_var}
GATEWAYAPI_PLUGIN_SHA256_amd64="b18ffefd53416f3c630d655e938fdf5b5b38bbf724326e20a124556bb134720d"
# shellcheck disable=SC2034
GATEWAYAPI_PLUGIN_SHA256_arm64="bf1a49a6bc052d4f1ad68b347bd0c365895f3d10cbe95b04f0ec015a558bf44a"

PLATFORM="$REPO_ROOT/k8s/platform"

log "Adding Helm repositories"
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update >/dev/null
helm repo add argo https://argoproj.github.io/argo-helm --force-update >/dev/null
helm repo update >/dev/null

if [[ "$TARGET" == "kind" && "${PRELOAD_IMAGES:-1}" == "1" ]]; then
  "$REPO_ROOT/scripts/preload-images.sh"
fi

# Monitoring first: the Argo Rollouts chart creates a ServiceMonitor, which needs its CRDs.
log "Installing kube-prometheus-stack $KPS_VERSION"
helm upgrade --install monitoring prometheus-community/kube-prometheus-stack \
  --version "$KPS_VERSION" --namespace monitoring --create-namespace \
  --values "$PLATFORM/kube-prometheus-stack-values.yaml" --wait --timeout 10m

log "Installing Envoy Gateway $ENVOY_GATEWAY_VERSION"
helm upgrade --install eg oci://docker.io/envoyproxy/gateway-helm \
  --version "$ENVOY_GATEWAY_VERSION" --namespace envoy-gateway-system --create-namespace \
  --wait --timeout 5m
kubectl wait --for=condition=Available deployment/envoy-gateway -n envoy-gateway-system --timeout=180s

log "Configuring GatewayClass 'envoy' ($TARGET)"
kubectl apply -f "$PLATFORM/gateway-${TARGET}.yaml"
kubectl wait --for=condition=Accepted gatewayclass/envoy --timeout=120s

# The controller downloads the plugin binary at startup and verifies its checksum.
arch="$(kubectl get nodes -o jsonpath='{.items[0].status.nodeInfo.architecture}')"
sha_var="GATEWAYAPI_PLUGIN_SHA256_${arch}"
[[ -n "${!sha_var:-}" ]] || die "no Gateway API plugin checksum for node architecture '$arch'"
plugin_url="https://github.com/argoproj-labs/rollouts-plugin-trafficrouter-gatewayapi/releases/download/${GATEWAYAPI_PLUGIN_VERSION}/gatewayapi-plugin-linux-${arch}"

log "Installing Argo Rollouts $ARGO_ROLLOUTS_VERSION + Gateway API plugin $GATEWAYAPI_PLUGIN_VERSION ($arch)"
helm upgrade --install argo-rollouts argo/argo-rollouts \
  --version "$ARGO_ROLLOUTS_VERSION" --namespace argo-rollouts --create-namespace \
  --values "$PLATFORM/argo-rollouts-values.yaml" \
  --set-json "controller.trafficRouterPlugins=[{\"name\":\"argoproj-labs/gatewayAPI\",\"location\":\"${plugin_url}\",\"sha256\":\"${!sha_var}\"}]" \
  --wait --timeout 5m

log "Provisioning Grafana dashboard"
kubectl apply -k "$PLATFORM"

ok "Platform add-ons installed"
for ns in monitoring envoy-gateway-system argo-rollouts; do
  kubectl get pods -n "$ns" --no-headers | awk -v ns="$ns" '{print "  " ns "/" $1, $3}'
done

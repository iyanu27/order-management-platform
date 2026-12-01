#!/usr/bin/env bash
# Snapshot cluster state into docs/evidence/<label>/ as proof of a release outcome.
#   ./scripts/capture-evidence.sh 02-canary-v2-promoted
# Prometheus is queried through the Kubernetes API server proxy, so no port-forward is needed.
source "$(dirname "$0")/lib.sh"
require kubectl jq curl

LABEL="${1:?usage: capture-evidence.sh LABEL}"
OUT="$REPO_ROOT/docs/evidence/$LABEL"
mkdir -p "$OUT"
PROM="/api/v1/namespaces/monitoring/services/monitoring-kube-prometheus-prometheus:9090/proxy/api/v1/query"

promql() {
  kubectl get --raw "${PROM}?query=$(jq -rn --arg q "$1" '$q|@uri')" |
    jq '{query: $q, result: [.data.result[] | {metric: .metric, value: .value[1]}]}' --arg q "$1"
}

log "Capturing evidence → docs/evidence/$LABEL"
{
  echo "# captured $(date -u +%Y-%m-%dT%H:%M:%SZ) from context $(kubectl config current-context)"
  kubectl argo rollouts get rollout storefront-api -n "$NAMESPACE" --no-color
} >"$OUT/rollout.txt"

kubectl get analysisruns -n "$NAMESPACE" -o json |
  jq '[.items[] | {
        name: .metadata.name,
        created: .metadata.creationTimestamp,
        phase: .status.phase,
        message: .status.message,
        metrics: [.status.metricResults[]? | {
          name, phase, successful, failed, inconclusive,
          measurements: [.measurements[]? | {phase, value, finishedAt}]
        }]
      }]' >"$OUT/analysisruns.json"

kubectl get replicasets -n "$NAMESPACE" -l app.kubernetes.io/name=storefront-api \
  -L rollouts-pod-template-hash -o wide >"$OUT/replicasets.txt"
kubectl get pods -n "$NAMESPACE" -o wide >"$OUT/pods.txt"
# Live traffic split as set by the Argo Rollouts Gateway API plugin.
kubectl get httproute storefront-api -n "$NAMESPACE" -o json |
  jq '{route: .metadata.name, backends: [.spec.rules[].backendRefs[] | {name, weight}]}' >"$OUT/httproute-weights.json"
kubectl get events -n "$NAMESPACE" --field-selector involvedObject.kind=Rollout \
  --sort-by=.lastTimestamp >"$OUT/rollout-events.txt"

# What a user sees right now through the Gateway.
for _ in $(seq 1 20); do curl -fsS http://localhost:8080/api/version || echo '{"error":"request failed"}'; echo; done |
  sort | uniq -c >"$OUT/live-version-sample.txt"

{
  echo '['
  promql 'sum by (version) (rate(http_requests_total{namespace="shop", route=~"/api.*"}[5m]))'
  echo ','
  promql 'sum by (version) (rate(http_requests_total{namespace="shop", route=~"/api.*", status_code!~"5.."}[5m])) / sum by (version) (rate(http_requests_total{namespace="shop", route=~"/api.*"}[5m]))'
  echo ','
  promql 'histogram_quantile(0.95, sum by (version, le) (rate(http_request_duration_seconds_bucket{namespace="shop", route=~"/api.*"}[5m])))'
  echo ']'
} | jq . >"$OUT/prometheus.json"

ok "Wrote $(find "$OUT" -type f | wc -l | tr -d ' ') files to docs/evidence/$LABEL"

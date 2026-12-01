# Progressive delivery

How a new API version reaches users, and how a bad one is stopped.

## Strategy

`k8s/base/api-rollout.yaml`:

| Step | Traffic to canary | Gate |
|---|---|---|
| 1 | 10% | pause 60s so the canary builds up a minute of metrics |
| 2 | 10% | **AnalysisRun**: 4 samples, 15s apart |
| 3 | 50% | pause 45s |
| 4 | 50% | **AnalysisRun**: 4 samples, 15s apart |
| 5 | 100% | canary becomes stable; the old ReplicaSet scales down |

Traffic is split by the Gateway API: the Argo Rollouts Gateway API plugin
(`trafficRouting.plugins.argoproj-labs/gatewayAPI`) sets the backend weights on HTTPRoute
`storefront-api`, and Envoy Gateway applies them. The percentages are exact request weights,
not replica ratios. The canary ReplicaSet is scaled to match its weight.

```bash
kubectl get httproute storefront-api -n shop -o jsonpath='{range .spec.rules[0].backendRefs[*]}{.name}={.weight}{"\n"}{end}'
```

## The gate

`k8s/base/api-analysis.yaml` defines two metrics, both computed **only over the canary pods**:

| Metric | Query (simplified) | Pass | Fail |
|---|---|---|---|
| `success-rate` | non-5xx / all, `/api` routes, 1m rate | ≥ 0.95 | < 0.95 |
| `p95-latency-seconds` | `histogram_quantile(0.95, …)`, `/api` routes, 1m rate | ≤ 0.5s | > 0.5s |

- **`failureLimit: 1`:** two failed samples fail the run. One noisy sample doesn't kill a release.
- **No data ⇒ Inconclusive, never pass.** `len(result) > 0 && …` means an empty Prometheus
  result counts as neither success nor failure. A canary nobody is calling can't sneak through.
- **Zero successes ⇒ 0, not empty.** The numerator uses `or vector(0)`, so a canary that fails
  every request gives a success rate of 0 rather than "no data".
- **Canary-only scope.** The run is given the canary's pod-template hash and filters
  `pod=~"storefront-api-<hash>-.*"`. Scoring all pods would let 90% healthy stable traffic hide
  a 100%-broken canary at a 10% weight.

## Failure injection

The API reads `FAIL_MODE` (`backend/src/config.ts`) to simulate bad releases from the same image:

| `FAIL_MODE` | Effect on `/api/*` | Expected outcome |
|---|---|---|
| `none` | normal | promoted |
| `partial` | 30% of requests return 500 | aborted by `success-rate` |
| `error` | every request returns 500 | aborted by `success-rate` |
| `slow` | +1.2s per request | aborted by `p95-latency-seconds` |
| `not-ready` | `/ready` returns 503 | pods never become ready; rollout stalls (Kubernetes readiness, not analysis) |

Liveness, health and metrics endpoints are unaffected, so a "bad" pod still runs and reports
metrics, like a real regression would.

## Running it

```bash
make release VERSION=v2.0.0                     # healthy → promoted
make release VERSION=v3.0.0 FAIL_MODE=partial   # → aborted, v2 keeps serving
make rollback VERSION=v2.0.0                    # Degraded → Healthy (instant)
make release VERSION=v3.0.1 FAIL_MODE=slow      # → aborted on latency
make watch                                      # live tree view in another terminal
make demo                                       # all of the above + evidence capture
```

`scripts/release.sh` builds and scans the images, loads them into kind, patches the Rollout
(image, `APP_VERSION`, `FAIL_MODE`) in one JSON patch, and waits. It exits 0 if the version was
promoted and 1 if it was aborted.

## What abort looks like

1. The AnalysisRun turns `Failed`. The Rollout sets the canary weight back to 0 immediately,
   so the canary backend in the HTTPRoute stops receiving traffic.
2. The Rollout phase becomes `Degraded`, with the message `RolloutAborted`.
3. After `abortScaleDownDelaySeconds` (30s) the canary pods are deleted.
4. The stable ReplicaSet was never scaled down, so users saw at most one analysis window of
   errors on 10% of traffic.
5. `StorefrontRolloutDegraded` fires in Prometheus. See [runbook.md](runbook.md#rollout-aborted).

## Evidence

Captured by `scripts/capture-evidence.sh` during `make demo` and by the
[E2E workflow](../.github/workflows/e2e-canary.yml). See [evidence/README.md](evidence/README.md).

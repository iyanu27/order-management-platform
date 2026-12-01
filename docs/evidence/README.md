# Evidence

Each folder is a snapshot written by `scripts/capture-evidence.sh` at one stage of
`make demo`. Nothing here is hand-edited. Captured on 2026-12-01 on kind (3 nodes, arm64)
with Envoy Gateway 1.10.0, Argo Rollouts 1.10.2 and the Gateway API plugin v0.18.0.

| Folder | Stage | What it should show |
|---|---|---|
| `01-baseline-v1` | v1.0.0 deployed | Rollout Healthy, 3 pods on one revision, all traffic v1.0.0 |
| `02-canary-v2-promoted` | v2.0.0 released | Both AnalysisRuns Successful: success rate 1.0, p95 ≈ 10–16 ms. 20/20 live requests on v2.0.0 |
| `03-canary-v3-errors-aborted` | v3.0.0, `FAIL_MODE=partial` | AnalysisRun Failed at the 10% step: `success-rate` 0.53 then 0.63 (< 0.95). Rollout Degraded, HTTPRoute back to 100/0, 20/20 live requests on v2.0.0 |
| `04-canary-v3-latency-aborted` | v3.0.1, `FAIL_MODE=slow` | AnalysisRun Failed at the 10% step: `p95-latency-seconds` 2.43s (> 0.5s) while `success-rate` stayed 1.0. 20/20 live requests on v2.0.0 |
| `05-final-stable-v2` | after rollback | Rollout Healthy on v2.0.0 |

Files in each folder:

| File | Content |
|---|---|
| `rollout.txt` | `kubectl argo rollouts get rollout` tree (revisions, ReplicaSets, AnalysisRuns) |
| `analysisruns.json` | Every AnalysisRun with its phase and each measured value |
| `replicasets.txt`, `pods.txt` | Which versions were running |
| `httproute-weights.json` | stable/canary backend weights on HTTPRoute `storefront-api` at capture time |
| `rollout-events.txt` | Rollout events (step changes, aborts) |
| `live-version-sample.txt` | 20 requests to `/api/version` through the Gateway, counted by response |
| `prometheus.json` | Request rate, success rate and p95 latency by version (5m window) |

To reproduce: `make up && make demo`, or run the **E2E canary on kind** workflow in GitHub
Actions and download the `canary-evidence` artifact.

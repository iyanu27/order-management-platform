# Architecture

## Overview

```text
                    ┌──────────────────────── kind / EKS cluster ─────────────────────────┐
                    │                                                                       │
 Browser ──HTTP──▶ Envoy Gateway ──/──────▶ storefront-web (nginx, static SPA)             │
                    │      │                                                                │
                    │      └──/api──┬─ weight 100-N ─▶ storefront-api-stable ─▶ stable pods │
                    │               └─ weight N ──────▶ storefront-api-canary ─▶ canary pods│
                    │                                                         │             │
                    │                                              postgres (StatefulSet)   │
                    │                                                                       │
                    │  loadgen ──▶ Envoy Gateway (synthetic shoppers, ~8 req/s)              │
                    │                                                                       │
                    │  Prometheus ◀── scrape /metrics (ServiceMonitor, 10s)                  │
                    │      ▲                                                                │
                    │      └── Argo Rollouts AnalysisRun (canary pods only) ── promote/abort│
                    │  Grafana ── dashboard "Storefront — Progressive Delivery"             │
                    └───────────────────────────────────────────────────────────────────────┘
```

## Components

| Layer | What | Where |
|---|---|---|
| Web | React + TypeScript SPA (catalogue, cart, checkout, order lookup), served by unprivileged nginx on :8080 | `frontend/` |
| API | Node 22 + Express 5 + Prisma. Catalogue, server-priced cart quotes, transactional checkout, order history | `backend/` |
| Data | PostgreSQL 16 StatefulSet. Prisma migrations run in an init container before each new API version starts | `k8s/base/postgres.yaml` |
| Routing | Envoy Gateway implementing the Kubernetes Gateway API: one `Gateway`, HTTPRoutes for `/api` and `/` | `k8s/base/gateway.yaml`, `k8s/platform/gateway-*.yaml` |
| Delivery | Argo Rollouts canary; the Gateway API plugin sets HTTPRoute backend weights | `k8s/base/api-rollout.yaml` |
| Gate | AnalysisTemplate: success rate ≥ 95% and p95 ≤ 500 ms, measured on canary pods only | `k8s/base/api-analysis.yaml` |
| Observability | kube-prometheus-stack, ServiceMonitor, PrometheusRule alerts, provisioned Grafana dashboard | `k8s/base/api-monitoring.yaml`, `k8s/platform/` |
| Traffic | In-cluster load generator that goes through the Envoy proxy, so it follows the real canary weights | `k8s/base/loadgen.yaml` |
| Infra (AWS) | Terraform: VPC, EKS, ECR, KMS, GitHub OIDC deploy role | `terraform/environments/dev/` (see [eks.md](eks.md)) |
| CI/CD | GitHub Actions: quality/security gate, E2E canary on kind, EKS deploy | `.github/workflows/` |

## Request path

1. The Envoy proxy (managed by Envoy Gateway for the `storefront` Gateway) receives
   `GET /api/products`. On kind it's exposed as NodePort 30080, mapped to `localhost:8080`;
   on EKS, as an NLB.
2. HTTPRoute `storefront-api` matches `/api` and lists two backends: `storefront-api-stable`
   (weight 100) and `storefront-api-canary` (weight 0). During a canary, the Argo Rollouts
   Gateway API plugin rewrites those weights to 90/10, then 50/50. Envoy Gateway translates
   the route into a weighted Envoy cluster, so N% of requests go to the canary.
3. Argo Rollouts keeps each Service's selector pinned to its ReplicaSet with the
   `rollouts-pod-template-hash` label, so "stable" and "canary" always mean exact pod sets.
4. The API records `http_requests_total` and `http_request_duration_seconds` with `route`,
   `status_code` and `version` labels. Prometheus adds `pod` and `namespace`.

## Why canary analysis targets canary pods only

A global success-rate query dilutes a broken release. At a 10% canary weight, a version
that fails *every* request still shows ~90% global success. The AnalysisTemplate receives
the canary ReplicaSet's pod-template hash (`podTemplateHashValue: Latest`) and filters on
`pod=~"storefront-api-<hash>-.*"`, so the gate measures exactly the new version.

## Release lifecycle

```text
patch Rollout (image, APP_VERSION, FAIL_MODE)
  → canary ReplicaSet created (init container runs migrations)
  → setWeight 10 → pause 60s → AnalysisRun (4 samples × 15s)
  → setWeight 50 → pause 45s → AnalysisRun
  → 100%: canary becomes stable, old ReplicaSet scaled down
  ✗ any AnalysisRun Failed → abort: weight back to 0, canary scaled down after 30s,
    Rollout phase Degraded, stable version never stopped serving
```

## Design decisions and trade-offs

| Decision | Why | Trade-off |
|---|---|---|
| Canary on the API only; web uses a rolling update | Behaviour changes and failures live in the API. The SPA is static files | A breaking SPA change isn't gated by metrics |
| Migrations in an init container | Every version guarantees its schema before serving; `prisma migrate deploy` takes an advisory lock | Migrations must be backward compatible (expand/contract), because the old version keeps serving during the canary |
| In-cluster load generator | Analysis needs traffic; a lab cluster has no users | Synthetic traffic is read-only plus cart pricing; checkout isn't exercised continuously |
| Inconclusive on no data | An empty Prometheus result must not count as a pass | A canary with no traffic pauses rather than promotes |
| PostgreSQL in-cluster | Free and self-contained on kind | On EKS, Amazon RDS (Multi-AZ, backups, PITR) is the right choice |
| Gateway API on Envoy Gateway | Vendor-neutral Kubernetes routing API (the successor to Ingress); weights are a first-class HTTPRoute field; Envoy Gateway is a CNCF implementation; ingress-nginx was retired in 2026 | The Argo Rollouts integration is a plugin binary the controller downloads at startup (pinned by version and SHA-256) rather than built in |
| Kustomize overlays (kind / eks) | One base, environment differences stay small and reviewable | No Helm chart for the app |

# Storefront: Progressive Delivery Platform

An ecommerce app (catalogue, cart, checkout, order history) shipped through a canary pipeline
that **decides by itself whether a release is safe**. Argo Rollouts shifts real traffic to each
new API version in stages. Prometheus measures the new version's own error rate and latency.
A bad release is rolled back automatically before most users see it.

Runs end to end on a laptop with [kind](https://kind.sigs.k8s.io/). Terraform for an AWS EKS
environment (VPC, EKS, ECR, KMS, GitHub OIDC) is included and validated, ready to apply.

```text
git push ─▶ CI gate: tests · typecheck · npm audit · Trivy · kubeconform · Checkov · shellcheck
              │
release ─▶ build + scan image ─▶ patch Rollout
              │
              ▼
   10% traffic ─▶ analysis ─▶ 50% traffic ─▶ analysis ─▶ 100% (promoted)
                     │                          │
                     └──── success < 95% or p95 > 500 ms ────▶ abort: traffic back to stable
```

![Storefront running on kind at http://localhost:8080](docs/images/storefront.png)

![Grafana during two releases: v2.1.0 takes over from v2.0.0; v2.2.0 gets 10% of traffic at a 79% success rate and is aborted](docs/images/grafana-canary.png)

*Grafana, two releases in one window. **Traffic split:** v2.1.0 (yellow) takes over from v2.0.0 (green) in steps. v2.2.0 (blue) then gets 10% of traffic. **Success rate:** v2.2.0 drops to 79%, the gate aborts it, and its traffic returns to v2.1.0. Stable versions stay at 100% throughout.*

## What this demonstrates

- **Metric-gated canary releases.** Argo Rollouts shifting Gateway API HTTPRoute weights on Envoy Gateway, gated
  by a Prometheus AnalysisTemplate that scores **only the canary's pods**, so a broken release
  can't hide behind healthy stable traffic. ([docs/progressive-delivery.md](docs/progressive-delivery.md))
- **Proven failure handling.** Built-in failure modes (`FAIL_MODE=partial|error|slow`) create
  bad releases on demand. The demo shows two of them aborted while the stable version keeps
  serving. ([docs/evidence/](docs/evidence/README.md))
- **Observability.** RED metrics labelled by version, business metrics (orders, revenue,
  checkout failures), alert rules, and a provisioned Grafana dashboard.
- **Security by default.** Restricted Pod Security, non-root read-only containers, default-deny
  NetworkPolicies, Trivy and npm-audit gates, OIDC instead of AWS keys.
  ([docs/security.md](docs/security.md), [docs/threat-model.md](docs/threat-model.md))
- **Infrastructure as code.** Terraform for EKS, Checkov-scanned, with cost and teardown notes.
  ([docs/eks.md](docs/eks.md))

## Results

From `make demo` on kind ([full evidence](docs/evidence/README.md)):

| Release | What was wrong | Gate measurement (canary pods only) | Outcome |
|---|---|---|---|
| v2.0.0 | nothing | success rate 1.0 · p95 ≈ 10 ms | ✅ promoted after both gates |
| v3.0.0 | 30% of API calls fail | success rate 0.53 → 0.63 (threshold 0.95) | 🛑 aborted at 10% traffic |
| v3.0.1 | +1.2 s per request | p95 2.43 s (threshold 0.5 s), success rate still 1.0 | 🛑 aborted at 10% traffic |

During both aborts, 20 of 20 sampled user requests were served by the stable v2.0.0, and the
HTTPRoute weights were back at 100/0. The latency case shows why the gate checks more than
errors: the slow release never returned a single 5xx.

## Stack

| Area | Tools |
|---|---|
| App | React 19 + Vite + TypeScript · Node 22 + Express 5 + Prisma · PostgreSQL 16 |
| Containers | Multi-stage Docker builds, non-root, Trivy-scanned |
| Kubernetes | kind (local) / Amazon EKS · Kustomize overlays |
| Delivery | Argo Rollouts (canary) + Gateway API plugin · Envoy Gateway (Gateway API) |
| Observability | kube-prometheus-stack (Prometheus, Grafana) · ServiceMonitor · PrometheusRule |
| CI/CD | GitHub Actions: quality gate, E2E canary on kind, EKS deploy via OIDC |
| IaC | Terraform (VPC, EKS, ECR, KMS, IAM) · Checkov |

## Quick start (kind)

### Prerequisites

Docker (Docker Desktop or OrbStack, about 6 GB RAM allocated), and:

```bash
brew install kind kubectl helm argoproj/tap/kubectl-argo-rollouts trivy jq
```

> **Apple silicon:** make sure `DOCKER_DEFAULT_PLATFORM` is **not** set to `linux/amd64`, or
> kind nodes run under emulation and `kubeadm init` fails. The scripts unset it for you. See
> [TROUBLESHOOTING.md](TROUBLESHOOTING.md).

### Run

```bash
make up        # kind cluster + add-ons + build/scan v1.0.0 + deploy   (~10 min the first time)
open http://localhost:8080
```

### Ship releases

```bash
make watch                                      # in a second terminal: live rollout view
make release VERSION=v2.0.0                     # healthy: promoted after two analysis gates
make release VERSION=v3.0.0 FAIL_MODE=partial   # 30% errors: aborted, v2.0.0 keeps serving
make rollback VERSION=v2.0.0                    # return the Degraded rollout to Healthy
make demo                                       # the full scenario + evidence capture (~15 min)
```

### Look inside

```bash
make grafana              # http://localhost:3001  (admin / storefront-admin)
                          #   → Dashboards → "Storefront — Progressive Delivery"
make rollouts-dashboard   # http://localhost:3100  Argo Rollouts UI
make prometheus           # http://localhost:9090
```

### Tear down

```bash
make down
```

Run `make help` for every target.

## Local development without Kubernetes

```bash
docker compose up --build          # web http://localhost:5173 · API http://localhost:3000
```

Or run the pieces directly. The Vite dev server proxies `/api` to the API:

```bash
docker compose up -d postgres
cd backend && cp .env.example .env && npm install && npx prisma migrate deploy && npm run seed && npm run dev
cd frontend && npm install && npm run dev
```

## API

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/products[?category=]` | Catalogue |
| GET | `/api/products/:id` | One product |
| GET | `/api/categories` | Categories with product counts |
| POST | `/api/products` | Create a product (no auth, see security gaps) |
| POST | `/api/cart/quote` | Price a cart on the server: subtotal, shipping, stock check |
| POST | `/api/checkout` | Place an order: transactional, never oversells |
| GET | `/api/orders?email=` | Recent orders for a customer |
| GET | `/api/orders/:id` | One order |
| GET | `/api/version` | Running version (handy for watching a canary) |
| GET | `/live`, `/ready`, `/health` | Liveness, readiness (checks DB), info |
| GET | `/metrics` | Prometheus metrics |

## Repository layout

```text
backend/                 API (Express + Prisma), tests, Dockerfile
frontend/                Storefront SPA (React + Vite), nginx config, Dockerfile
k8s/
  base/                  Namespace, Postgres, API Rollout + services + analysis + monitoring,
                         web, Gateway + HTTPRoutes, NetworkPolicies, load generator
  overlays/kind/         Local images
  overlays/eks/          ECR images, CI RoleBinding
  platform/              Helm values, GatewayClass/EnvoyProxy per target, Grafana dashboard
scripts/                 cluster-up, install-addons, build-images, deploy, release, rollback,
                         demo, capture-evidence, preload-images, cluster-down
terraform/environments/dev/   VPC, EKS, ECR, KMS, GitHub OIDC role
.github/workflows/       ci.yml · e2e-canary.yml · deploy-eks.yml
docs/                    architecture, progressive delivery, runbook, security,
                         threat model, EKS guide, cost/teardown, evidence
```

## CI/CD

| Workflow | Trigger | What it does |
|---|---|---|
| [`ci.yml`](.github/workflows/ci.yml) | push / PR to `main` | API typecheck + tests + audit · web build + audit · image build + Trivy · kubeconform (incl. CRDs) · Terraform fmt/validate + Checkov · shellcheck |
| [`e2e-canary.yml`](.github/workflows/e2e-canary.yml) | manual, weekly | Spins up kind in the runner and runs `make demo`; uploads the evidence as an artifact |
| [`deploy-eks.yml`](.github/workflows/deploy-eks.yml) | manual | OIDC to AWS → build, Trivy, push to ECR → patch the Rollout → wait for promote/abort |

## Status and limitations

- **kind:** fully scripted, with an end-to-end demo.
- **EKS:** Terraform validated and Checkov-clean, **not yet applied**. Apply it with
  [docs/eks.md](docs/eks.md) (about $7/day while running).
- Traffic goes through the Kubernetes Gateway API (Envoy Gateway), not the retired
  ingress-nginx. HTTPS listeners and cert-manager are the next step.
- No customer or admin authentication, no TLS on kind, no image signing. See
  [docs/security.md](docs/security.md#known-gaps) for the full list and next steps.

## Docs

[Architecture](docs/architecture.md) ·
[Progressive delivery](docs/progressive-delivery.md) ·
[Runbook](docs/runbook.md) ·
[Security](docs/security.md) ·
[Threat model](docs/threat-model.md) ·
[EKS](docs/eks.md) ·
[Cost & teardown](docs/cost-and-teardown.md) ·
[Evidence](docs/evidence/README.md) ·
[Troubleshooting](TROUBLESHOOTING.md)

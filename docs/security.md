# Security controls

## Supply chain and build

| Control | Implementation |
|---|---|
| Image vulnerability gate | Trivy fails CI on any **fixable** HIGH/CRITICAL finding (`ci.yml`, `scripts/build-images.sh`, `deploy-eks.yml`) |
| Dependency audit | `npm audit --omit=dev --audit-level=high` for API and web in CI |
| Transitive CVE fixes | `overrides` in `backend/package.json` pin patched `effect` and `deepmerge-ts` (pulled in by the Prisma CLI) |
| Minimal runtime image | Multi-stage builds. The API runtime has production deps only, with npm, npx, corepack and yarn removed. The web image is `nginx-unprivileged` |
| Pinned versions | Helm chart versions pinned in `install-addons.sh`; Trivy action pinned to a commit SHA; Terraform modules and providers pinned with a lock file |
| Immutable registry tags | ECR repositories use `IMMUTABLE` tags and scan on push |
| No long-lived cloud keys | GitHub Actions assumes an AWS role through OIDC, limited to this repository's `main` branch and `dev` environment |
| IaC scanning | Checkov runs on Terraform in CI. Accepted findings carry inline `checkov:skip` reasons |
| Manifest validation | kubeconform validates both overlays, including the Argo Rollouts and Prometheus Operator CRD schemas |

## Runtime (Kubernetes)

| Control | Implementation |
|---|---|
| Pod Security Standards | Namespace `shop` enforces the `restricted` profile |
| Non-root, no privilege escalation | Every pod: `runAsNonRoot`, explicit UID, `allowPrivilegeEscalation: false`, `capabilities: drop [ALL]`, `seccompProfile: RuntimeDefault` |
| Read-only root filesystem | Every container; writable `emptyDir` only at `/tmp` (and `/var/run/postgresql` for Postgres) |
| No service account tokens | `automountServiceAccountToken: false` on all workloads |
| Network segmentation | Default-deny ingress **and** egress in `shop`, plus explicit allows (see `k8s/base/networkpolicies.yaml`): Envoy proxy → web/API, Prometheus → API metrics, API → Postgres, everyone → DNS |
| Secrets | DB credentials are generated per cluster (`openssl rand`) by `scripts/deploy.sh` into a Secret, never committed |
| Resource limits | Requests on every container and memory limits; no CPU limits, to avoid CFS throttling |
| Disruption budget | PodDisruptionBudget keeps at least one API pod during node drains |

## Application

| Control | Implementation |
|---|---|
| Input validation | zod schemas on every write endpoint (types, bounds, email format, max cart size) |
| Server-side pricing | Totals are always computed by the API from database prices, never from client input |
| No overselling | Stock is decremented with a conditional update (`stock >= quantity`) inside the checkout transaction |
| HTTP hardening | helmet headers, `x-powered-by` disabled, 100 kB JSON body limit; nginx sends `nosniff`, `DENY` framing and hides its version |
| Bounded metric cardinality | Metrics label routes by template (`/api/products/:id`), and unknown paths as `unmatched` |
| Structured logs | JSON request logs with request IDs, no request bodies or PII |

## Known gaps

These are deliberate scope limits for a portfolio lab, listed so they aren't mistaken for oversights:

- **Authentication:** none. Product creation (`POST /api/products`) and order lookup by email are open. A real store needs customer accounts and an admin role.
- **TLS:** none on kind. On EKS, terminate TLS at the NLB with ACM, or use cert-manager.
- **Image signing:** images aren't signed or verified (cosign + an admission policy).
- **Admission policy:** no Kyverno or Gatekeeper; Pod Security Admission is the only admission control.
- **Secrets:** stored as Kubernetes Secrets. On EKS, use External Secrets Operator with AWS Secrets Manager.
- **Rate limiting:** none on checkout.
- **Lab credentials:** the Grafana admin password is a fixed value in the values file. Change it for anything beyond a laptop.

See [threat-model.md](threat-model.md) for the threats these controls address.

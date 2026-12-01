# Threat model

STRIDE-style review of the storefront and its delivery pipeline. Scope: the app, the
Kubernetes platform, and CI/CD. Out of scope: AWS account governance and end-user devices.

## Assets

- Customer data: names, emails, order history
- Product catalogue and stock levels
- Release integrity: what code runs in production
- Cloud credentials and cluster access

## Trust boundaries

1. Internet → Envoy Gateway proxy
2. Envoy proxy → pods in `shop`
3. API → PostgreSQL
4. GitHub Actions → AWS (OIDC) → EKS API
5. Developer laptop → kind cluster

## Threats and mitigations

| # | Threat | STRIDE | Mitigation | Status |
|---|---|---|---|---|
| T1 | A bad release (bug, regression, misconfig) reaches all users | Denial of service | Canary at 10% → 50% with automatic abort on success rate or p95 latency, measured on canary pods only | ✅ Demonstrated (see evidence) |
| T2 | Client tampers with prices or totals | Tampering | Server-side pricing from the DB; the client sends only product IDs and quantities | ✅ |
| T3 | Concurrent checkouts oversell stock | Tampering | Conditional decrement inside a transaction | ✅ |
| T4 | Malformed or oversized input crashes the API or pollutes data | Tampering / DoS | zod validation, body size limit, cart size limit | ✅ |
| T5 | Compromised pod moves laterally (e.g. reaches the DB) | Elevation of privilege | Default-deny NetworkPolicies; only API pods can reach Postgres | ✅ |
| T6 | Container breakout through root or extra capabilities | Elevation of privilege | Restricted PSS, non-root, drop ALL, read-only root FS, seccomp | ✅ |
| T7 | Vulnerable dependency or base image shipped | Tampering | Trivy and npm audit gates in CI; minimal runtime images | ✅ |
| T8 | Leaked static AWS keys from CI | Spoofing | No static keys; OIDC role limited to repo, branch and environment | ✅ (Terraform written, not yet applied) |
| T9 | CI role abused to change the whole cluster | Elevation of privilege | EKS access entry limited to the `shop` namespace (edit) | ✅ (Terraform written, not yet applied) |
| T10 | Tampered image tag swapped in the registry | Tampering | ECR immutable tags | ✅ on EKS; ❌ no signature verification |
| T11 | Anyone reads another customer's orders via `?email=` | Information disclosure | **None:** no authentication | ❌ Known gap |
| T12 | Anyone creates products | Tampering | **None:** no admin auth | ❌ Known gap |
| T13 | Checkout flood / scraping | DoS | **None:** no rate limiting | ❌ Known gap (add an Envoy Gateway `BackendTrafficPolicy` rate limit) |
| T14 | Traffic sniffed in transit | Information disclosure | No TLS on kind; NLB + ACM planned for EKS | ❌ Known gap |
| T15 | DB secret read from etcd | Information disclosure | EKS envelope encryption with KMS; kind is local only | ✅ on EKS |
| T16 | Release changes not attributable | Repudiation | Git history + GitHub Actions run logs; Rollout revision history | ⚠️ Partial (no audit log export) |

## Highest-value next steps

1. Customer and admin authentication (closes T11, T12).
2. TLS at the edge (T14).
3. Image signing with cosign + a Kyverno verify policy (T10).
4. Rate limiting on `/api/checkout` with an Envoy Gateway `BackendTrafficPolicy` (T13).

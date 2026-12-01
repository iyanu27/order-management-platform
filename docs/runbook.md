# Runbook

Operational procedures for the storefront. Commands assume namespace `shop` and the
kind context `kind-order-management-platform` (on EKS, use the EKS context).

## Quick status

```bash
kubectl argo rollouts get rollout storefront-api -n shop     # rollout, revisions, analysis
kubectl get pods -n shop -o wide
kubectl get analysisruns -n shop --sort-by=.metadata.creationTimestamp
curl -s http://localhost:8080/api/version                     # which version answers users
make grafana                                                  # http://localhost:3001
```

## Rollout aborted

*Alert: `StorefrontRolloutDegraded`. `kubectl argo rollouts status` reports `Degraded`.*

**What it means:** a canary failed analysis. Traffic is already back on the stable version,
and the canary pods are scaled down 30s after the abort. Users aren't affected; this is the
system working as designed.

1. Find out why:
   ```bash
   kubectl argo rollouts get rollout storefront-api -n shop
   kubectl get analysisrun -n shop -o json | jq '.items[-1].status.metricResults[] | {name, phase, measurements: [.measurements[].value]}'
   ```
   `success-rate` failing points to errors. `p95-latency-seconds` failing points to slowness.
2. Check the canary's logs while its pods still exist:
   ```bash
   kubectl logs -n shop -l app.kubernetes.io/name=storefront-api --all-containers --prefix --since=10m | grep '"level":"error"'
   ```
3. Bring the Rollout back to Healthy on the last good version. This is instant, because that ReplicaSet is already stable:
   ```bash
   make rollback VERSION=v2.0.0       # or ./scripts/rollback.sh v2.0.0
   ```
4. Fix forward with a new version (`make release VERSION=v2.0.1`). Don't re-release the bad tag.

## High error rate

*Alert: `StorefrontApiHighErrorRate`: success ratio < 95% for 5 minutes, outside a rollout.*

1. Which version? The alert has a `version` label. If it's a canary, see *Rollout aborted*.
2. Is the database up?
   ```bash
   kubectl get pods -n shop -l app.kubernetes.io/name=postgres
   kubectl exec -n shop deploy/loadgen -- curl -s http://storefront-gateway.envoy-gateway-system/api/products -o /dev/null -w '%{http_code}\n'
   ```
   API pods whose DB check fails report not-ready (`/ready` → 503) and drop out of the Service.
3. Was `FAIL_MODE` left on? `kubectl get rollout storefront-api -n shop -o jsonpath='{.spec.template.spec.containers[0].env}'`
4. If the stable version itself regressed after a config change, roll back:
   `kubectl argo rollouts undo storefront-api -n shop`

## High latency

*Alert: `StorefrontApiHighLatency`: p95 > 500ms for 10 minutes.*

1. Grafana → **p95 latency by version**: one version or all?
2. CPU throttling or OOM? `kubectl top pods -n shop` (needs metrics-server) or the Kubernetes dashboards bundled with kube-prometheus-stack.
3. Database: `kubectl exec -n shop postgres-0 -- psql -U storefront -c "select pid, now()-query_start as age, state, left(query,80) from pg_stat_activity order by age desc limit 10;"`

## Canary stuck in Paused / Inconclusive

The analysis found **no data** (empty Prometheus result). That usually means no traffic is reaching the canary.

1. Is the load generator running? `kubectl get deploy loadgen -n shop`
2. Is Prometheus scraping the canary pods?
   ```bash
   make prometheus   # then query: up{namespace="shop"}
   ```
3. After fixing the cause, continue or abort manually:
   ```bash
   kubectl argo rollouts promote storefront-api -n shop   # continue to the next step
   kubectl argo rollouts abort storefront-api -n shop     # or give up on this version
   ```

## Emergency: skip the canary

Only with a reviewed fix and an incident already open:

```bash
kubectl argo rollouts promote storefront-api -n shop --full
```

## Database access (lab)

```bash
kubectl exec -it -n shop postgres-0 -- psql -U storefront -d storefront
```

## Reset the lab

```bash
make down && make up
```

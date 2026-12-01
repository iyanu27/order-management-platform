# Troubleshooting

## kind

### `kind create cluster` fails in "Starting control-plane" (kubeadm init)

The stack trace ends in `runtime/asm_amd64.s`, but your Mac is Apple silicon.

Cause: `DOCKER_DEFAULT_PLATFORM=linux/amd64` is set, so the kind node runs amd64 binaries
under emulation and the kubelet never starts the control plane in time.

```bash
echo $DOCKER_DEFAULT_PLATFORM            # should be empty on Apple silicon
kind delete cluster --name order-management-platform
env -u DOCKER_DEFAULT_PLATFORM kind create cluster --config kind-config.yaml
```

The scripts in `scripts/` unset it automatically. Remove it from your shell or VS Code
terminal settings (`terminal.integrated.env.osx`) if you don't need it.

### Pods stuck in `ContainerCreating` with "Pulling image" for many minutes

Large image layers sometimes stall inside the kind node network while the same pull on the
host is fast. `scripts/install-addons.sh` already preloads all platform images from the host
(`scripts/preload-images.sh`). If a pod was stuck *before* its image was preloaded, delete it
so the kubelet retries with the local copy:

```bash
kubectl delete pod -n monitoring <pod>
```

If the host pull itself hangs, check the registry's CDN speed:

```bash
curl -sL -o /dev/null -w '%{size_download}B in %{time_total}s\n' \
  https://quay.io/v2/argoproj/argo-rollouts/blobs/sha256:990a9c434e5e0f11549a8d4a41a1991e621b04e30cd63269adbc97b1dc38fd7e
```

A few KB/s means quay.io's CDN is degraded from your network. Retry later or from another
network/VPN, or run the **E2E canary on kind** GitHub workflow, which uses GitHub's network.

### `kind load docker-image` fails with `content digest ... not found`

Docker's containerd image store exports multi-arch indexes whose other platforms were never
downloaded. Save only your platform and load the archive (this is what `preload-images.sh` does):

```bash
docker save --platform linux/arm64 -o /tmp/img.tar <image>
kind load image-archive /tmp/img.tar --name order-management-platform
```

### `http://localhost:8080` doesn't answer

```bash
kubectl get gateway storefront -n shop                 # PROGRAMMED should be True
kubectl get svc storefront-gateway -n envoy-gateway-system  # NodePort 80:30080
kubectl get pods -n envoy-gateway-system               # envoy-gateway + one envoy-shop-storefront-* proxy
lsof -i :8080                                          # something else on port 8080?
```

## Canary

### Rollout `Paused` with an Inconclusive AnalysisRun

No data reached Prometheus for the canary pods. Check that `loadgen` is running and that
`up{namespace="shop"}` is 1 in Prometheus, then `kubectl argo rollouts promote` or `abort`.
See [docs/runbook.md](docs/runbook.md#canary-stuck-in-paused--inconclusive).

### Rollout `Degraded`

That's an aborted canary working as intended. Return to the last good version:

```bash
make rollback VERSION=v2.0.0
```

## docker compose

```bash
docker compose ps
docker compose logs -f api
docker compose down -v && docker compose up --build   # -v wipes the local database
lsof -i :3000 ; lsof -i :5173                         # port conflicts
```

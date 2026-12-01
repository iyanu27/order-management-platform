#!/usr/bin/env bash
# Build both images for VERSION, scan them with Trivy, and load them into kind.
#   ./scripts/build-images.sh v2.0.0
# SKIP_SCAN=1 skips Trivy (faster local iteration; CI always scans).
source "$(dirname "$0")/lib.sh"
require docker kind

VERSION="${1:-${VERSION:-v1.0.0}}"
[[ "$VERSION" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "VERSION must look like v1.2.3 (got '$VERSION')"

log "Building storefront-api:$VERSION"
docker build --quiet -t "storefront-api:$VERSION" "$REPO_ROOT/backend" >/dev/null
log "Building storefront-web:$VERSION"
docker build --quiet -t "storefront-web:$VERSION" "$REPO_ROOT/frontend" >/dev/null

if [[ "${SKIP_SCAN:-0}" != "1" ]] && command -v trivy >/dev/null; then
  for image in storefront-api storefront-web; do
    log "Trivy scan $image:$VERSION (HIGH/CRITICAL, fixable)"
    trivy image --quiet --scanners vuln --severity HIGH,CRITICAL --ignore-unfixed \
      --exit-code 1 "$image:$VERSION"
  done
  ok "Images scanned clean"
fi

if [[ "$TARGET" == "kind" ]]; then
  log "Loading images into kind cluster '$CLUSTER_NAME'"
  kind load docker-image "storefront-api:$VERSION" "storefront-web:$VERSION" --name "$CLUSTER_NAME"
fi
ok "storefront-api:$VERSION and storefront-web:$VERSION ready"

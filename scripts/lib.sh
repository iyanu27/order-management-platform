#!/usr/bin/env bash
# Shared settings for the scripts in this directory. Source it, don't run it.
set -euo pipefail

export CLUSTER_NAME="${CLUSTER_NAME:-order-management-platform}"
export NAMESPACE="${NAMESPACE:-shop}"
export TARGET="${TARGET:-kind}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export REPO_ROOT

# A DOCKER_DEFAULT_PLATFORM of linux/amd64 on an Apple-silicon Mac makes kind nodes run
# amd64 binaries under emulation, and kubeadm init times out. Always build/run natively.
unset DOCKER_DEFAULT_PLATFORM

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok() { printf '\033[1;32m✓\033[0m %s\n' "$*"; }
die() {
  printf '\033[1;31m✗\033[0m %s\n' "$*" >&2
  exit 1
}

require() {
  for tool in "$@"; do
    command -v "$tool" >/dev/null 2>&1 || die "missing required tool: $tool (see README → Prerequisites)"
  done
}

require_kind_context() {
  local ctx
  ctx="$(kubectl config current-context 2>/dev/null || true)"
  [[ "$ctx" == "kind-${CLUSTER_NAME}" ]] || die "kubectl context is '$ctx', expected 'kind-${CLUSTER_NAME}'"
}

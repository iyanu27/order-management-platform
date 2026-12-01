#!/usr/bin/env bash
# Delete the local kind cluster and everything in it (including the Postgres volume).
source "$(dirname "$0")/lib.sh"
require kind
kind delete cluster --name "$CLUSTER_NAME"
ok "Cluster '$CLUSTER_NAME' deleted"

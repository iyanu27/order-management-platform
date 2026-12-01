#!/usr/bin/env bash
# End-to-end progressive delivery demo on kind, capturing evidence at each stage:
#   1. v2.0.0 healthy        -> canary promoted
#   2. v3.0.0 FAIL_MODE=partial -> success-rate gate aborts, v2 keeps serving
#   3. v3.0.1 FAIL_MODE=slow    -> latency gate aborts, v2 keeps serving
#   4. roll back the Degraded rollout to v2 (instant, no canary needed)
# Takes ~15 minutes. Assumes `make up` has run.
source "$(dirname "$0")/lib.sh"
S="$REPO_ROOT/scripts"

"$S/capture-evidence.sh" 01-baseline-v1

"$S/release.sh" v2.0.0 none || die "v2.0.0 should have been promoted"
"$S/capture-evidence.sh" 02-canary-v2-promoted

if "$S/release.sh" v3.0.0 partial; then die "v3.0.0 (partial failures) should have been aborted"; fi
"$S/capture-evidence.sh" 03-canary-v3-errors-aborted

log "Returning the Degraded rollout to the stable version (v2.0.0)"
"$S/rollback.sh" v2.0.0

if "$S/release.sh" v3.0.1 slow; then die "v3.0.1 (slow) should have been aborted"; fi
"$S/capture-evidence.sh" 04-canary-v3-latency-aborted

"$S/rollback.sh" v2.0.0
"$S/capture-evidence.sh" 05-final-stable-v2
ok "Demo complete. Evidence in docs/evidence/"

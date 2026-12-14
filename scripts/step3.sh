#!/usr/bin/env bash
# Step 3: forward exporter (customers + orders only).
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
step_init "$@"
[[ "$("$ROOT/scripts/status.sh" --step 2)" == done ]] || die "Step 2 is not done."
log "Step 3: schema linking source -> dest"
flag_set enable_schema_linking true
tf_apply -var enable_schema_linking=true -var "enable_evolution=$(flag_get enable_evolution)"

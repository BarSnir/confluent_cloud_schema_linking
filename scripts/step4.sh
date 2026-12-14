#!/usr/bin/env bash
# Step 4: customers v2 in the source default context; the exporter links it to the destination default.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
step_init "$@"
[[ "$("$ROOT/scripts/status.sh" --step 3)" == done ]] || die "Step 3 is not done."
log "Step 4: evolve customers in the source"
flag_set enable_evolution true
tf_apply -var "enable_schema_linking=$(flag_get enable_schema_linking)" -var enable_evolution=true

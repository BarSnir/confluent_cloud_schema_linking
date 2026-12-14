#!/usr/bin/env bash
# Step 1: environments, Kafka cluster (Basic, no topics) + auto-provisioned Schema Registry (scripts/wait-sr.sh),
# service accounts/keys/bindings, 3 source schemas. Terraform prompts for the API key and secret.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
step_init "$@"
log "Step 1: environments, Schema Registry, accounts, keys, schemas"
tf_apply
log "Actual SR regions: source=$(tfout source_sr_region) dest=$(tfout dest_sr_region)  (wanted us-east1 / us-west1)"

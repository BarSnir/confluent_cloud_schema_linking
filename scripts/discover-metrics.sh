#!/usr/bin/env bash
# Lists real Schema Registry metric names from the Metrics API. Needs the metrics key from Terraform.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
LOG_FILE=/dev/null
key="$(tfout metrics_key_id)"
printf 'user = "%s:%s"\n' "$key" "$(tfout metrics_key_secret)" | curl -fs -K - \
  'https://api.telemetry.confluent.cloud/v2/metrics/cloud/descriptors/metrics?resource_type=schema_registry' \
  | jq -r '.data[] | "\(.name)\t\(.description)"'

#!/usr/bin/env bash
# Step 2: Prometheus + Grafana (docker compose). Secret goes only into a gitignored 0600 file.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
step_init "$@"
[[ "$("$ROOT/scripts/status.sh" --step 1)" == done ]] || die "Step 1 is not done."
log "Step 2: monitoring"
umask 077
SOURCE_SR_ID="$(src_sr)" DEST_SR_ID="$(dst_sr)" METRICS_KEY_ID="$(tfout metrics_key_id)" \
  envsubst '${SOURCE_SR_ID} ${DEST_SR_ID} ${METRICS_KEY_ID}' \
  <"$MON_DIR/prometheus/prometheus.yml.tpl" >"$MON_DIR/prometheus/prometheus.yml"
printf '%s' "$(tfout metrics_key_secret)" >"$MON_DIR/prometheus/metrics.secret"
chmod 644 "$MON_DIR/prometheus/prometheus.yml" "$MON_DIR/prometheus/metrics.secret" # readable inside container; file is gitignored
docker compose -f "$MON_DIR/docker-compose.yml" up -d 2>&1 | tee -a "$LOG_FILE" >/dev/null
log "Grafana: http://localhost:3000 (dashboard bsnir-schema-exporter)"

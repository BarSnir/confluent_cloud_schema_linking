#!/usr/bin/env bash
# Usage: start.sh --all | --step N | --upto N  [--yes]   (without options it does nothing)
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

FROM=1; UPTO=4; GO=0
while (($#)); do
  case "$1" in
    --all) GO=1 ;;
    --step) FROM="$2"; UPTO="$2"; GO=1; shift ;;
    --upto) UPTO="$2"; GO=1; shift ;;
    --yes) YES=1 ;;
    -h|--help) sed -n '2p' "$0"; exit 0 ;;
    *) die "unknown option $1" ;;
  esac; shift
done
export YES DRY_RUN LOG_FILE
if [[ "$GO" != 1 ]]; then
  cat <<'USAGE'
Nothing is started automatically. Run the steps yourself:
  ./scripts/step1.sh   environments, Kafka (Basic, no topics), Schema Registry, accounts, 3 schemas
  ./scripts/step2.sh   exporter source -> dest (customers + orders)
  ./scripts/step3.sh   customers v2 in the source
  ./scripts/step4.sh   Prometheus + Grafana
  ./scripts/verify.sh N   check step N      ./scripts/status.sh   what exists now
Or in one go: ./scripts/start.sh --all  (or --upto N / --step N)
USAGE
  exit 0
fi

preflight
log "Logging to $LOG_FILE"
for n in $(seq "$FROM" "$UPTO"); do
  st="$("$ROOT/scripts/status.sh" --step "$n" 2>/dev/null || echo not-started)"
  if [[ "$st" == done ]]; then log "Step $n already done, skipping."; continue; fi
  "$ROOT/scripts/step$n.sh"
  if true; then
    [[ "$n" == 4 || "$n" == 3 ]] && sleep 5
    "$ROOT/scripts/verify.sh" "$n" || warn "verify step $n reported failures (exporters/metrics can lag; re-run verify.sh $n)"
    ((n < UPTO)) && pause_step
  fi
done

cat <<SUMMARY

== Summary (no secrets) ==
source env : $(src_env)   SR: $(src_sr)  $(tfout source_sr_endpoint)  region: $(tfout source_sr_region)
dest env   : $(dst_env)   SR: $(dst_sr)  $(tfout dest_sr_endpoint)  region: $(tfout dest_sr_region)
Grafana    : http://localhost:3000
Billing continues until you run ./scripts/teardown.sh
SUMMARY

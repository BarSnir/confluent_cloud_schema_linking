#!/usr/bin/env bash
# Usage: teardown.sh [--monitoring-only] [--step 4|3] [--dry-run] [--yes] [--purge-local]
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

MODE=full; STEP=""; PURGE=0
while (($#)); do
  case "$1" in
    --monitoring-only) MODE=monitoring ;;
    --step) MODE=step; STEP="$2"; shift ;;
    --dry-run) DRY_RUN=1 ;;
    --yes) YES=1 ;;
    --purge-local) PURGE=1 ;;
    -h|--help) sed -n '2p' "$0"; exit 0 ;;
    *) die "unknown option $1" ;;
  esac; shift
done
export YES DRY_RUN LOG_FILE
run() { if [[ "$DRY_RUN" == 1 ]]; then log "dry-run: $*"; else "$@"; fi; }

monitoring_down() {
  log "Stopping bsnir monitoring stack"
  run docker compose -f "$MON_DIR/docker-compose.yml" down -v 2>&1 | tee -a "$LOG_FILE" >/dev/null || true
  run rm -f "$MON_DIR/prometheus/prometheus.yml" "$MON_DIR/prometheus/metrics.secret"
}

delete_exporter() { # name <src|dst>
  local st; st="$(exporter_state "$1" "$2")"
  assert_bsnir "$1"
  [[ "$st" == MISSING ]] && { log "exporter $1 not present"; return; }
  log "Pausing then deleting exporter $1 (was $st)"
  run sr_api "$2" "/exporters/$1/pause" -X PUT >>"$LOG_FILE" 2>&1 || true
  run sr_api "$2" "/exporters/$1" -X DELETE >>"$LOG_FILE" 2>&1 || warn "could not delete $1"
}

if [[ "$MODE" == monitoring ]]; then monitoring_down; exit 0; fi
tf_init
if ! have_state; then
  warn "No Terraform state. Not guessing. List leftovers by hand:"
  echo "  Confluent Cloud UI: delete environments, service accounts and API keys whose name starts with $PREFIX"
  [[ "$MODE" == full ]] && monitoring_down
  exit 1
fi
# Environment names come from the state itself (outputs can be empty after a partial destroy).
names=()
while IFS= read -r line; do [[ -n "$line" ]] && names+=("$line"); done < <(tf show -json 2>/dev/null | jq -r '.values.root_module.resources[]? | select(.type=="confluent_environment") | .values.display_name' || true)
((${#names[@]})) || die "No environment names in Terraform output. Nothing to tear down, or state is incomplete."
assert_bsnir "${names[@]}"
S=src; D=dst

if [[ "$MODE" == step ]]; then
  [[ "$STEP" == 4 || "$STEP" == 3 ]] || die "--step supports 3 (linking) or 4 (upgrade)"
  confirm "Undo step $STEP?" || die Aborted.
  if [[ "$STEP" == 4 ]]; then
    warn "Removes v2 from the source only; the destination copy stays until the full teardown."
    run bash -c "source '$ROOT/scripts/lib.sh'; flag_set enable_evolution false"
  else
    [[ "$(flag_get enable_evolution)" == true ]] && die "Undo step 4 first."
    delete_exporter bsnir-exporter-source-to-dest "$S"
    run bash -c "source '$ROOT/scripts/lib.sh'; flag_set enable_schema_linking false"
  fi
  [[ "$DRY_RUN" == 1 ]] && exit 0
  tf_apply; exit 0
fi

echo "About to DESTROY these environments and everything in them:"; printf '  - %s\n' "${names[@]}"
[[ "$DRY_RUN" == 1 ]] || confirm "" "destroy bsnir" || die Aborted.

monitoring_down
[[ -n "$(src_env)" ]] && delete_exporter bsnir-exporter-source-to-dest "$S"
if [[ "$DRY_RUN" == 1 ]]; then log "dry-run: would run terraform destroy"; exit 0; fi
# Schemas live inside the environments and are removed with them. Destroying them one by one fails
# ("Version 2 not found") once the registry is gone, so drop them from state first.
for r in $(tf state list 2>/dev/null | grep '^confluent_schema\.' || true); do tf state rm "$r" >/dev/null; done
ensure_credentials
tf destroy -auto-approve || die "destroy failed. Read the error above and re-run teardown.sh (credentials: source ./scripts/login.sh)."

log "Verifying Terraform state is empty"
left="$(tf state list 2>/dev/null || true)"
if [[ -n "$left" ]]; then
  warn "LEFTOVERS in Terraform state:"; echo "$left"
  echo "Re-run teardown.sh, or delete the bsnir-* items in the Confluent Cloud UI."
  exit 1
fi
if [[ "$PURGE" == 1 ]]; then rm -rf "$ROOT/logs" "$TF_DIR"/terraform.tfstate* "$TF_DIR/flags.auto.tfvars" "$TF_DIR/tfplan"; fi
log "Teardown complete. No Terraform-managed resources left."

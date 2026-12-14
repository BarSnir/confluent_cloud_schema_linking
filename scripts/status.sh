#!/usr/bin/env bash
# Read-only. Prints not started / done / broken per step, from live checks.
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
LOG_FILE=/dev/null

step_state() { # step_state N -> not-started|done|broken
  have_state || { echo not-started; return; }
  local ds; local s=src d=dst
  case "$1" in
    1) [[ -z "$(src_env)" ]] && { echo not-started; return; }
       local n; n="$(subjects "$s" | grep -c '^bsnir-.*-value$' || true)"
       [[ "$n" == 3 ]] && echo done || { [[ "$n" == 0 ]] && echo not-started || echo broken; } ;;
    3) [[ "$(flag_get enable_schema_linking)" == true ]] || { echo not-started; return; }
       ds="$(subjects "$d" ':*:')"
       if [[ "$(exporter_state bsnir-exporter-source-to-dest "$s")" == RUNNING ]] \
          && grep -q 'bsnir-customers-value' <<<"$ds" && grep -q 'bsnir-orders-value' <<<"$ds" \
          && ! grep -q 'bsnir-audit-value' <<<"$ds"; then echo done; else echo broken; fi ;;
    4) [[ "$(flag_get enable_evolution)" == true ]] || { echo not-started; return; }
       if [[ "$(exporter_state bsnir-exporter-source-to-dest "$s")" == RUNNING ]] \
          && sr_api dst /subjects/bsnir-customers-value/versions/latest 2>/dev/null | grep -q loyalty_tier; then echo done; else echo broken; fi ;;
    2) local t; t="$(curl -fs localhost:9090/api/v1/targets 2>/dev/null | jq -r '[.data.activeTargets[].health]|if length==0 then "none" elif all(.=="up") then "up" else "down" end' 2>/dev/null || echo none)"
       case "$t" in up) echo done ;; none) echo not-started ;; *) echo broken ;; esac ;;
  esac
}

if [[ "${1:-}" == "--step" ]]; then step_state "$2"; exit 0; fi
for n in 1 2 3 4; do printf 'step %s: %s\n' "$n" "$(step_state "$n")"; done

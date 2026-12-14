#!/usr/bin/env bash
# Per-step checks; prints "what you should see now". Usage: verify.sh <step>
set -euo pipefail
# shellcheck source=lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
LOG_FILE=/dev/null
s=src; d=dst; fail=0
ok()  { echo "  OK   $*"; }
bad() { echo "  FAIL $*"; fail=1; }

case "${1:?step}" in
1) echo "Step 1: source has exactly 3 subjects, destination has none"
   n="$(subjects "$s" | sort | tr '\n' ' ')"
   [[ "$n" == "bsnir-audit-value bsnir-customers-value bsnir-orders-value " ]] && ok "source: $n" || bad "source subjects: $n"
   if [[ "$(exporter_state bsnir-exporter-source-to-dest "$s")" == MISSING ]]; then
     [[ -z "$(subjects "$d" ':*:')" ]] && ok "destination empty" || bad "destination not empty"
   else
     ok "destination not checked: the exporter already exists (step 2 done), so it is expected to hold linked subjects"
   fi ;;
3) echo "Step 3: exporter RUNNING; destination DEFAULT context has customers+orders; audit absent"
   [[ "$(exporter_state bsnir-exporter-source-to-dest "$s")" == RUNNING ]] && ok "exporter RUNNING" || bad "exporter not RUNNING"
   ds="$(subjects "$d" ':*:')"; echo "$ds" | sed 's/^/       /'
   for x in customers orders; do grep -qx "bsnir-$x-value" <<<"$ds" && ok "$x in destination default" || bad "$x missing"; done
   grep -q 'bsnir-audit-value' <<<"$ds" && bad "audit leaked to destination! stop and report" || ok "audit absent"
   grep -q '^:\.' <<<"$ds" && bad "unexpected non-default context in destination" || ok "no non-default contexts" ;;
4) echo "Step 4: customers v2 (loyalty_tier) in source default, and the same v2 in destination default"
   sr_api src /subjects/bsnir-customers-value/versions/latest 2>/dev/null | grep -q loyalty_tier && ok "source latest has loyalty_tier" || bad "source latest lacks loyalty_tier"
   found=0; for _ in $(seq 1 12); do sr_api dst /subjects/bsnir-customers-value/versions/latest 2>/dev/null | grep -q loyalty_tier && { found=1; break; }; sleep 10; done
   [[ "$found" == 1 ]] && ok "destination latest has loyalty_tier (linked)" || bad "destination did not receive v2 within 2 min"
   [[ "$(exporter_state bsnir-exporter-source-to-dest "$s")" == RUNNING ]] && ok "exporter still RUNNING" || bad "exporter not RUNNING"
   grep -q 'bsnir-audit-value' <<<"$(subjects "$d" ':*:')" && bad "audit leaked" || ok "audit still absent" ;;
2) echo "Step 2: Prometheus target UP; Grafana reachable (waits up to 2 min)"
   up=0; gf=0
   for _ in $(seq 1 24); do
     curl -fs localhost:9090/api/v1/targets 2>/dev/null | jq -e '.data.activeTargets|length>0 and all(.health=="up")' >/dev/null 2>&1 && up=1
     curl -fs localhost:3000/api/health >/dev/null 2>&1 && gf=1
     [[ "$up" == 1 && "$gf" == 1 ]] && break
     sleep 5
   done
   [[ "$up" == 1 ]] && ok "Prometheus target UP" || { bad "Prometheus target not UP: $(curl -s localhost:9090/api/v1/targets | jq -r '[.data.activeTargets[].lastError]|join(",")' 2>/dev/null)"; }
   [[ "$gf" == 1 ]] && ok "Grafana up (http://localhost:3000, dashboard bsnir-schema-exporter)" || bad "Grafana down" ;;
*) die "step must be 1-4" ;;
esac
exit "$fail"

#!/usr/bin/env bash
# Called by Terraform (local-exec). Waits until Schema Registry exists in an environment.
# Confluent provisions it automatically after the first Kafka cluster in the environment
# (same region); create/delete APIs for SR were removed (srcm v2 ended 2025-05-03).
# Needs env vars CC_KEY, CC_SECRET, ENV_ID. Polls GET /srcm/v3/clusters (up to ~15 min).
set -euo pipefail
: "${CC_KEY:?}" "${CC_SECRET:?}" "${ENV_ID:?}"
for _ in $(seq 1 90); do
  out="$(printf 'user = "%s:%s"\n' "$CC_KEY" "$CC_SECRET" | curl -sS -K - -w '\n%{http_code}' "https://api.confluent.cloud/srcm/v3/clusters?environment=$ENV_ID")" || out=$'\n000'
  code="${out##*$'\n'}"; body="${out%$'\n'*}"
  if [[ "$code" == 2* ]]; then
    n="$(jq '.data|length' <<<"$body")"
    if [[ "$n" -gt 0 ]]; then echo "Schema Registry present in $ENV_ID: $(jq -r '.data[0].id + " " + .data[0].spec.region' <<<"$body")"; exit 0; fi
  else
    echo "HTTP $code from srcm/v3/clusters: $body" >&2
  fi
  sleep 10
done
echo "Schema Registry did not appear in $ENV_ID after 15 min" >&2; exit 1

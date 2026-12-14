# Rendered by scripts/step4.sh via envsubst. The secret is NOT here: it is read from password_file.
global:
  scrape_interval: 60s
scrape_configs:
  - job_name: bsnir-confluent-schema-registry
    scrape_interval: 60s
    scrape_timeout: 30s
    scheme: https
    metrics_path: /v2/metrics/cloud/export
    honor_timestamps: true
    static_configs:
      - targets: ["api.telemetry.confluent.cloud"]
    params:
      "resource.schema_registry.id": ["${SOURCE_SR_ID}", "${DEST_SR_ID}"]
    basic_auth:
      username: "${METRICS_KEY_ID}"
      password_file: /etc/prometheus/metrics.secret

output "source_environment_id" { value = confluent_environment.source.id }
output "dest_environment_id" { value = confluent_environment.dest.id }
output "environment_names" { value = [confluent_environment.source.display_name, confluent_environment.dest.display_name] }
output "source_sr_id" { value = data.confluent_schema_registry_cluster.source.id }
output "dest_sr_id" { value = data.confluent_schema_registry_cluster.dest.id }
output "source_sr_endpoint" { value = data.confluent_schema_registry_cluster.source.rest_endpoint }
output "dest_sr_endpoint" { value = data.confluent_schema_registry_cluster.dest.rest_endpoint }
output "source_sr_region" { value = data.confluent_schema_registry_cluster.source.region }
output "dest_sr_region" { value = data.confluent_schema_registry_cluster.dest.region }
output "metrics_key_id" { value = confluent_api_key.metrics.id }

# Sensitive: read only by scripts/step4.sh to render a gitignored file. Never printed.
output "metrics_key_secret" {
  value     = confluent_api_key.metrics.secret
  sensitive = true
}

# Sensitive: used only by scripts/lib.sh to call the Schema Registry REST API. Never printed.
output "source_sr_key_id" { value = confluent_api_key.sr_source.id }
output "dest_sr_key_id" { value = confluent_api_key.sr_dest.id }
output "source_sr_key_secret" {
  value     = confluent_api_key.sr_source.secret
  sensitive = true
}
output "dest_sr_key_secret" {
  value     = confluent_api_key.sr_dest.secret
  sensitive = true
}

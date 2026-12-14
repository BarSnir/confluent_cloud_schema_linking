# Step 2: forward exporter, created on the source SR, writing to the destination SR.
# Subjects are listed explicitly; never ":*:" (bidirectional setup).
resource "confluent_schema_exporter" "source_to_dest" {
  count = var.enable_schema_linking ? 1 : 0

  name         = "bsnir-exporter-source-to-dest"
  context_type = "DEFAULT"                                       # everything stays in the default context on both sides
  subjects     = ["bsnir-customers-value", "bsnir-orders-value"] # NOT bsnir-audit-value

  schema_registry_cluster { id = data.confluent_schema_registry_cluster.source.id }
  rest_endpoint = data.confluent_schema_registry_cluster.source.rest_endpoint

  credentials {
    key    = confluent_api_key.sr_source.id
    secret = confluent_api_key.sr_source.secret
  }

  destination_schema_registry_cluster {
    id            = data.confluent_schema_registry_cluster.dest.id
    rest_endpoint = data.confluent_schema_registry_cluster.dest.rest_endpoint
    credentials {
      key    = confluent_api_key.sr_dest.id
      secret = confluent_api_key.sr_dest.secret
    }
  }

  depends_on = [confluent_schema.source, confluent_role_binding.dest_subjects]
}

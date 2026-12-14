# Step 1: three schemas in the source default context only.
locals {
  source_subjects = {
    "bsnir-customers-value" = "customers.avsc"
    "bsnir-orders-value"    = "orders.avsc"
    "bsnir-audit-value"     = "audit.avsc"
  }
}

resource "confluent_schema" "source" {
  for_each = local.source_subjects

  schema_registry_cluster { id = data.confluent_schema_registry_cluster.source.id }
  rest_endpoint = data.confluent_schema_registry_cluster.source.rest_endpoint
  subject_name  = each.key
  format        = "AVRO"
  schema        = file("${path.module}/schemas/${each.value}")
  hard_delete   = true

  credentials {
    key    = confluent_api_key.sr_source.id
    secret = confluent_api_key.sr_source.secret
  }
}

# Step 3: evolve in the SOURCE default context (behind enable_evolution). The forward exporter
# carries the new version to the destination default context. Everything stays in "default".
resource "confluent_schema" "source_customers_v2" {
  count = var.enable_evolution ? 1 : 0

  schema_registry_cluster { id = data.confluent_schema_registry_cluster.source.id }
  rest_endpoint = data.confluent_schema_registry_cluster.source.rest_endpoint
  subject_name  = "bsnir-customers-value"
  format        = "AVRO"
  schema        = file("${path.module}/schemas/customers_v2.avsc")
  hard_delete   = true

  credentials {
    key    = confluent_api_key.sr_source.id
    secret = confluent_api_key.sr_source.secret
  }

  depends_on = [confluent_schema.source]
}

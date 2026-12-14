# Environments, Schema Registry lookup, service accounts, API keys, role bindings.
#
# NOTE: provider v2.96 has no resource for the Schema Registry cluster, only a data source.
# Confluent provisions it after the first Kafka cluster in each environment (see below).

locals {
  prefix = "bsnir"
}

resource "confluent_environment" "source" {
  display_name = "${local.prefix}-env-source"
  stream_governance { package = "ADVANCED" }
}

resource "confluent_environment" "dest" {
  display_name = "${local.prefix}-env-dest"
  stream_governance { package = "ADVANCED" }
}

# Schema Registry is provisioned automatically by Confluent after the first Kafka cluster in an
# environment (same region). Approved by the owner: one Basic cluster per environment, NO topics.
resource "confluent_kafka_cluster" "source" {
  display_name = "${local.prefix}-kafka-source"
  availability = "SINGLE_ZONE"
  cloud        = "GCP"
  region       = var.source_region
  basic {}
  environment { id = confluent_environment.source.id }
}

resource "confluent_kafka_cluster" "dest" {
  display_name = "${local.prefix}-kafka-dest"
  availability = "SINGLE_ZONE"
  cloud        = "GCP"
  region       = var.dest_region
  basic {}
  environment { id = confluent_environment.dest.id }
}

# Wait for the auto-provisioned Schema Registry to appear.
resource "terraform_data" "wait_sr_source" {
  provisioner "local-exec" {
    command = "${path.module}/../scripts/wait-sr.sh"
    environment = {
      CC_KEY    = var.confluent_cloud_api_key
      CC_SECRET = var.confluent_cloud_api_secret
      ENV_ID    = confluent_environment.source.id
    }
  }
  depends_on = [confluent_kafka_cluster.source]
}

resource "terraform_data" "wait_sr_dest" {
  provisioner "local-exec" {
    command = "${path.module}/../scripts/wait-sr.sh"
    environment = {
      CC_KEY    = var.confluent_cloud_api_key
      CC_SECRET = var.confluent_cloud_api_secret
      ENV_ID    = confluent_environment.dest.id
    }
  }
  depends_on = [confluent_kafka_cluster.dest]
}

data "confluent_schema_registry_cluster" "source" {
  environment { id = confluent_environment.source.id }
  depends_on = [terraform_data.wait_sr_source]
}

data "confluent_schema_registry_cluster" "dest" {
  environment { id = confluent_environment.dest.id }
  depends_on = [terraform_data.wait_sr_dest]
}

resource "confluent_service_account" "source" {
  display_name = "${local.prefix}-sa-source"
  description  = "Owns the source Schema Registry and its exporters"
}

resource "confluent_service_account" "dest" {
  display_name = "${local.prefix}-sa-dest"
  description  = "Writes to the destination Schema Registry"
}

resource "confluent_service_account" "metrics" {
  display_name = "${local.prefix}-sa-metrics"
  description  = "Read-only, Metrics API for Prometheus"
}

# --- Role bindings ---------------------------------------------------------------------------
resource "confluent_role_binding" "source_subjects" {
  principal   = "User:${confluent_service_account.source.id}"
  role_name   = "ResourceOwner"
  crn_pattern = "${data.confluent_schema_registry_cluster.source.resource_name}/subject=*"
}

resource "confluent_role_binding" "dest_subjects" {
  principal   = "User:${confluent_service_account.dest.id}"
  role_name   = "ResourceOwner"
  crn_pattern = "${data.confluent_schema_registry_cluster.dest.resource_name}/subject=*"
}

resource "confluent_role_binding" "metrics_source" {
  principal   = "User:${confluent_service_account.metrics.id}"
  role_name   = "MetricsViewer"
  crn_pattern = confluent_environment.source.resource_name
}

resource "confluent_role_binding" "metrics_dest" {
  principal   = "User:${confluent_service_account.metrics.id}"
  role_name   = "MetricsViewer"
  crn_pattern = confluent_environment.dest.resource_name
}

# --- API keys --------------------------------------------------------------------------------
resource "confluent_api_key" "sr_source" {
  display_name = "${local.prefix}-key-sr-source"
  owner {
    id          = confluent_service_account.source.id
    api_version = confluent_service_account.source.api_version
    kind        = confluent_service_account.source.kind
  }
  managed_resource {
    id          = data.confluent_schema_registry_cluster.source.id
    api_version = data.confluent_schema_registry_cluster.source.api_version
    kind        = data.confluent_schema_registry_cluster.source.kind
    environment { id = confluent_environment.source.id }
  }
  depends_on = [confluent_role_binding.source_subjects]
}

resource "confluent_api_key" "sr_dest" {
  display_name = "${local.prefix}-key-sr-dest"
  owner {
    id          = confluent_service_account.dest.id
    api_version = confluent_service_account.dest.api_version
    kind        = confluent_service_account.dest.kind
  }
  managed_resource {
    id          = data.confluent_schema_registry_cluster.dest.id
    api_version = data.confluent_schema_registry_cluster.dest.api_version
    kind        = data.confluent_schema_registry_cluster.dest.kind
    environment { id = confluent_environment.dest.id }
  }
  depends_on = [confluent_role_binding.dest_subjects]
}

# Cloud resource management key (no managed_resource) for the Metrics API.
resource "confluent_api_key" "metrics" {
  display_name = "${local.prefix}-key-metrics"
  owner {
    id          = confluent_service_account.metrics.id
    api_version = confluent_service_account.metrics.api_version
    kind        = confluent_service_account.metrics.kind
  }
  depends_on = [confluent_role_binding.metrics_source, confluent_role_binding.metrics_dest]
}

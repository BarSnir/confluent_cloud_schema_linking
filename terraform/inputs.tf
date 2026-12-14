# All Terraform inputs live here. No defaults for credentials.
# Values come from the terminal env vars TF_VAR_confluent_cloud_api_key / TF_VAR_confluent_cloud_api_secret
# (set once with: source ./scripts/login.sh). Terraform maps TF_VAR_<name> to each input below automatically.

variable "confluent_cloud_api_key" {
  description = "Confluent Cloud API key (Cloud resource management scope)"
  type        = string
  sensitive   = true
}

variable "confluent_cloud_api_secret" {
  description = "Confluent Cloud API secret"
  type        = string
  sensitive   = true
}

variable "enable_schema_linking" {
  description = "Step 2: forward exporter"
  type        = bool
  default     = false
}

variable "enable_evolution" {
  description = "Step 3: register customers v2 in the source (reaches the destination via the exporter)"
  type        = bool
  default     = false
}

variable "source_region" {
  description = "GCP region of the source Kafka cluster (the Schema Registry follows it)"
  type        = string
  default     = "us-east1"
}

variable "dest_region" {
  description = "GCP region of the destination Kafka cluster (the Schema Registry follows it)"
  type        = string
  default     = "us-west1"
}

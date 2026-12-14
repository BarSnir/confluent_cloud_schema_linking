# Schema Linking demo on Confluent Cloud (GCP)

Schema Linking between two Confluent Cloud environments (`bsnir-env-source` us-east1 -> `bsnir-env-dest` us-west1), managed with Terraform, with Prometheus + Grafana dashboards for exporter metrics. No topics. Confluent only provisions Schema Registry after the first Kafka cluster in an environment, so each environment gets one minimal Basic cluster (`bsnir-kafka-source`, `bsnir-kafka-dest`) used only for that. Every resource is prefixed `bsnir-`.

Full design and rules: [AGENTS.md](AGENTS.md).

## The four steps

1. **Step 1 - Source setup:** two environments with a Schema Registry each, service accounts and keys, and three schemas registered in the source.
2. **Step 2 - Monitoring:** Prometheus and Grafana show the exporter state, errors, progress and transfer rate.
3. **Step 3 - Schema Linking:** an exporter (`context_type = DEFAULT`) links only `bsnir-customers-value` and `bsnir-orders-value` into the destination's default context, and `bsnir-audit-value` stays behind.
4. **Step 4 - Upgrade:** `bsnir-customers-value` gets a new version in the source, and the same exporter carries it to the destination. Everything stays in the default context on both sides, with no reverse exporter.

## Prerequisites

```
brew install terraform jq gettext
# Docker Desktop with the compose plugin
```

No Confluent CLI is needed. You need a Confluent Cloud API key and secret (Cloud resource management scope).

**Credentials:** the first step asks for them once (the secret is hidden) and Terraform reads them from the terminal env vars `TF_VAR_confluent_cloud_api_key` and `TF_VAR_confluent_cloud_api_secret`, which map to the inputs declared in `terraform/inputs.tf`. A step only sets them for its own run. To keep them for the next steps and for teardown, set them once in your terminal:

```
source ./scripts/login.sh
```

Nothing is written to disk.

## Run

Nothing runs automatically. Each command creates the step and, only if it succeeds (`&&`), runs its verification script:

```
# Step 1: environments, Kafka (Basic, no topics), Schema Registry, accounts, 3 schemas
# verify: source has exactly 3 subjects, destination is empty (checked only before step 3)
./scripts/step1.sh && ./scripts/verify.sh 1

# Step 2: Prometheus + Grafana
# verify: Prometheus target UP, Grafana answers (waits up to 2 min)
./scripts/step2.sh && ./scripts/verify.sh 2

# Step 3: exporter source -> dest (customers + orders)
# verify: exporter RUNNING, customers + orders in dest, audit absent
./scripts/step3.sh && ./scripts/verify.sh 3

# Step 4: customers v2 in the source, carried to the dest by the exporter
# verify: loyalty_tier in source and dest (waits up to 2 min)
./scripts/step4.sh && ./scripts/verify.sh 4
```

If `verify.sh` fails, wait a minute and run it alone (`./scripts/verify.sh N`). Exporters and metrics can lag. Do not start the next step until it passes.

Each step refuses to run if the previous one is not done. Every `terraform apply` runs with `-auto-approve`: Terraform prints the plan and asks only for the API key and secret, with no `yes` confirmation. Billing starts as soon as a step runs.

Other commands:

```
./scripts/status.sh                # what exists right now (read-only)
./scripts/discover-metrics.sh      # real Schema Registry metric names from the Metrics API
./scripts/start.sh --all           # optional: all four steps in order, pausing between them
./scripts/start.sh --step 3 | --upto 3
source ./scripts/login.sh          # keep the API key/secret in this terminal for all steps and teardown
```

`start.sh` runs `verify.sh` after each step it creates. When you run a step yourself, run `verify.sh N` right after it, as in the list above.

What each check proves:

| Command | Passes when |
|---|---|
| `./scripts/verify.sh 1` | the source has exactly 3 subjects, and the destination is empty (checked only before step 3) |
| `./scripts/verify.sh 2` | the Prometheus target is UP and Grafana answers (waits up to 2 minutes) |
| `./scripts/verify.sh 3` | the exporter is RUNNING, the destination has customers + orders, and audit is absent |
| `./scripts/verify.sh 4` | customers v2 (`loyalty_tier`) is in the source and in the destination, and the exporter is still RUNNING |

`start.sh` without options does nothing and prints this list. Terraform shows its own plan and prompts for the key and secret, and applies without a confirmation. Running `start.sh` twice is safe: finished steps are skipped. Logs go to `logs/` (gitignored, secrets redacted).

Endpoints: Grafana http://localhost:3000 (dashboard `bsnir-schema-exporter`), Prometheus http://localhost:9090.

### Known unverified points

- Schema Registry has no Terraform resource and cannot be created directly. It appears automatically after the Basic Kafka cluster, in the same region. Terraform waits for it with `scripts/wait-sr.sh` (up to 15 min).
- The actual Schema Registry region may differ from us-east1 / us-west1. The summary prints what was provisioned.
- Dashboard metrics use the real names seen in Prometheus (`confluent_kafka_schema_registry_exporter_tasks`, `..._exporter_starting_progress`, `..._schema_transfer_success_total`, `..._schema_count`). Run `discover-metrics.sh` to list all available ones.

## Teardown

Billing (Advanced governance, about $1/hour per environment) continues until teardown finishes.

```
./scripts/teardown.sh                    # full teardown, asks you to type: destroy bsnir
./scripts/teardown.sh --dry-run          # print what would be removed, change nothing
./scripts/teardown.sh --monitoring-only  # just stop Prometheus + Grafana
./scripts/teardown.sh --step 4           # undo step 4 (removes v2 from the source; the destination copy stays until full teardown)
./scripts/teardown.sh --step 3           # undo step 3, the exporter (after step 4)
./scripts/teardown.sh --yes              # no prompts
./scripts/teardown.sh --purge-local      # also delete logs/, local state and rendered files
./scripts/status.sh                      # afterwards: every step should say "not-started"

# Teardown needs the credentials too: run `source ./scripts/login.sh` first, or it asks once.
```

Full teardown order: stop docker stack -> pause and delete the exporter -> `terraform destroy` -> verify the Terraform state is empty.

It works from a partial state. It only touches resources named `bsnir-*` and aborts otherwise. If Terraform state is lost it does not guess. It tells you to delete the leftovers by hand in the Confluent Cloud UI (anything named `bsnir-*`).

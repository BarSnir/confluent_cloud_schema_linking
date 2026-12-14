# Agents.md — Schema Linking demo on Confluent Cloud (GCP)

Audience: Claude Code running on the owner's machine. Read this whole file before doing anything.

## 1. Goal

A 4-step demo of **Schema Linking** between two Confluent Cloud environments, fully managed with **Terraform**, ending with **Prometheus + Grafana** dashboards for schema exporter metrics.

Hard constraints from the owner:

- Every resource (environments, service accounts, API keys, exporters, subjects, docker containers, files) is named with the prefix `bsnir-`.
- Everything is Terraform, except what Terraform cannot do (see "Gaps").
- **No topics.** Confluent no longer lets you create Schema Registry without a Kafka cluster (SR is auto-provisioned after the first cluster, same region; create API removed 2025-05-03). The owner approved ONE minimal Basic Kafka cluster per environment (`bsnir-kafka-source`, `bsnir-kafka-dest`) with no topics, only to get Schema Registry.
- Both environments use Stream Governance **ADVANCED**.
- Cloud: **GCP**. Source: `us-east1`. Destination: `us-west1`.
- Steps 1–3 use **public** Schema Registry endpoints. Private networking is out of scope for the demo (see section 8).

## 2. Operating rules

1. **Never** print, log or commit secrets. Credentials are Terraform inputs declared in `terraform/inputs.tf` (sensitive, no defaults), supplied through the terminal env vars `TF_VAR_confluent_cloud_api_key` / `TF_VAR_confluent_cloud_api_secret` (set with `source ./scripts/login.sh`, or asked once by the first step). Never write them to a file. Keep `*.tfstate*`, `*.tfvars`, `.env`, `*.secret` in `.gitignore` before the first `terraform init`.
2. Run `terraform plan` and show the summary. **Ask before every `terraform apply` and `destroy`.** Advanced governance is billed per environment per hour (docs say "starting at $1/hour"), so remind the owner to run `./scripts/teardown.sh` when finished (section 7). Prefer the scripts over raw `terraform` commands once they exist.
3. Do not use the wildcard `":*:"` in any exporter that is part of a bidirectional setup. It exports imported contexts too and can create loops or nested contexts. Always list subjects explicitly.
4. Do not claim something works until you have verified it against the live environment. Mark anything unverified as such.
5. When the docs and reality disagree, stop and report. Do not silently work around it.
6. No Confluent CLI. Terraform creates; verification uses the Schema Registry REST API with the SR keys from Terraform outputs.

## 3. Requirements and documentation (keep this table)

| # | Requirement | Status | Source |
|---|---|---|---|
| 1 | Schema Linking between two Schema Registries in two environments | Supported | https://docs.confluent.io/cloud/current/sr/schema-linking.html |
| 2 | Some schemas bidirectional: each direction exports to a different context; the receiving side reads (cannot write) the imported context | Supported | same page, section "Schema Registry clusters can export schemas to each other" |
| 3 | Export only selected subjects | Supported via `--subjects` / exporter `subjects` | same page, "Configuration options" |
| 4 | Schema Linking over private networking | Supported only with `https://<lsrc-id>.<region>.<cloud>.private.confluent.cloud`. CCN, PNI and Multi-PLATT endpoints are not supported | https://docs.confluent.io/cloud/current/sr/fundamentals/sr-private-link.html#use-schema-linking-with-private-endpoints |
| 5 | Registries in different regions with private endpoints | Supported | https://docs.confluent.io/cloud/current/sr/fundamentals/sr-private-link.html#faq |
| 6 | GCP `us-east1` and `us-west1` | Schema Registry listed in both; Private Service Connect inbound for Serverless. Private-networking support per region is inferred, not stated per region | https://docs.confluent.io/cloud/current/get-started/regions.html |
| 7 | Private access of the owner's own clients to SR on GCP | Only Private Service Connect. No CCN for Schema Registry on GCP | https://docs.confluent.io/cloud/current/sr/fundamentals/sr-private-link.html (Limitations) |
| 8 | AuthN/AuthZ: service accounts + RBAC, or OAuth | Supported | https://docs.confluent.io/cloud/current/sr/schema-linking.html#role-based-access-control-rbac-for-schema-linking |
| 9 | Exporter monitoring via Metrics API | Supported: `exporter_tasks`, `exporter_starting_progress`, `schema_transfer_success_total` | https://docs.confluent.io/cloud/current/sr/schema-linking.html#monitor-a-schema-exporter |
| 10 | Manage as code | Terraform resource `confluent_schema_exporter`; Terraform provider >= 2.24.0 for private endpoints | https://registry.terraform.io/providers/confluentinc/confluent/latest/docs/resources/confluent_schema_exporter |
| 11 | Prerequisites | CLI >= 4.29.0, Stream Governance Essentials or higher | https://docs.confluent.io/cloud/current/sr/fundamentals/sr-private-link.html#prerequisites |
| 12 | Limits | Max 10 exporters per Schema Registry; per environment 10 (Essentials) / 100 (Advanced) | https://docs.confluent.io/cloud/current/sr/schema-linking.html#limitations-and-considerations |
| 13 | Prometheus scraping of Confluent Cloud | `/v2/metrics/cloud/export` with `resource.schema_registry.id`, Cloud API key scoped to *Cloud resource management*, MetricsViewer role | https://docs.confluent.io/cloud/current/monitoring/metrics-api.html |

Known doc inconsistency: the "deployment strategies" table on the Schema Linking page lists only internet networking, while the private-networking page says private endpoints are supported. Verify live before promising it to anyone.

## 4. RESOLVED: Schema Registry without a Kafka cluster is not possible

The Confluent docs say the Schema Registry cluster is instantiated in the same region **when the first Kafka cluster is created** in an environment (https://docs.confluent.io/cloud/current/stream-governance/packages.html). The owner wants **no** Kafka cluster. There is a Terraform resource `confluent_schema_registry_cluster` (needs `package` and `region.id`), but the `confluent_schema_registry_region` data source is deprecated with no replacement (https://github.com/confluentinc/terraform-provider-confluent/issues/373), so it is **not confirmed** that SR can be provisioned this way.

Do this before anything else:

1. Check the current provider docs for `confluent_schema_registry_cluster`.
2. In a throwaway attempt (`plan` first), try to create the environment with `stream_governance { package = "ADVANCED" }` and then the SR cluster without any Kafka cluster. Also check `confluent schema-registry cluster enable --help` in the CLI.
3. Outcomes:
   - **Works:** continue, and tell the owner.
   - **Does not work:** STOP and ask the owner. The fallback is one minimal Basic Kafka cluster per environment, in the target region, with no topics. That violates a stated constraint, so it needs explicit approval.
4. Also check where the SR physically lands (docs say SR region follows the first cluster's region). If `us-east1` / `us-west1` cannot be honored, report what was actually provisioned.

## 5. Naming and layout

Suggested names (adjust only if the provider forces it):

| Thing | Name |
|---|---|
| Source environment | `bsnir-env-source` |
| Destination environment | `bsnir-env-dest` |
| Service accounts | `bsnir-sa-source`, `bsnir-sa-dest`, `bsnir-sa-metrics` |
| API keys (display names) | `bsnir-key-sr-source`, `bsnir-key-sr-dest`, `bsnir-key-metrics` |
| Exporters | `bsnir-exporter-source-to-dest` (step 2), `bsnir-exporter-dest-to-source` (step 3) |
| Subjects | `bsnir-customers-value`, `bsnir-orders-value`, `bsnir-audit-value` |
| Docker containers / network | `bsnir-prometheus`, `bsnir-grafana`, `bsnir-net` |

```
.
├── Agents.md
├── .gitignore
├── terraform/
│   ├── providers.tf        # confluentinc/confluent, pinned version >= 2.24.0
│   ├── inputs.tf           # all inputs: API key/secret (sensitive), feature flags
│   ├── main.tf             # environments, SR, service accounts, keys, role bindings
│   ├── schemas.tf          # confluent_schema resources
│   ├── exporters.tf        # confluent_schema_exporter (behind feature flags)
│   ├── outputs.tf          # SR ids and endpoints (non-sensitive only)
│   └── schemas/*.avsc
├── monitoring/
│   ├── docker-compose.yml
│   ├── prometheus/prometheus.yml.tpl
│   └── grafana/{provisioning,dashboards}/
└── scripts/
    ├── lib.sh              # shared helpers: logging, preflight, confirm, guards
    ├── start.sh            # main entry point, see section 7
    ├── teardown.sh         # main entry point, see section 7
    ├── step1.sh … step4.sh # one per demo step, called by start.sh
    ├── status.sh           # what exists right now
    └── verify.sh           # per-step checks from section 6
```

Use feature flags so the owner can apply step by step during the session.

## 6. The four steps

### Step 1 — Source Schema Registry with three schemas

Terraform:
- Environments `bsnir-env-source` and `bsnir-env-dest`, both ADVANCED governance.
- Schema Registry in both (see section 4).
- Service accounts and API keys (source SR key, dest SR key), role bindings:
  - `bsnir-sa-dest`: `ResourceOwner` on `Subject:*` of the destination SR. For `AUTO` context type the docs say to prefix the binding with the destination context. Verify and adjust.
  - `bsnir-sa-source`: `ResourceOwner` on `Subject:*` of the source SR (needed to create and manage exporters).
- Three Avro schemas registered **only in the source default context**: `bsnir-customers-value`, `bsnir-orders-value`, `bsnir-audit-value`. Keep them small (3–4 fields each).

Verify:
```
confluent schema-registry subject list --environment <src>
```
Expect exactly the three subjects. Destination must be empty.

### Step 2 — Schema Linking (public endpoints), only 2 of 3 schemas

Terraform: exporter `bsnir-exporter-source-to-dest`, created on the source SR, writing to the destination SR using the destination service account key.
- `subjects = ["bsnir-customers-value", "bsnir-orders-value"]` (NOT `bsnir-audit-value`)
- `context_type = AUTO` (default; lands in `.lsrc-<source-id>`)
- Destination URL is the **public** endpoint (`https://psrc-….gcp.confluent.cloud`). It must be an FQDN, not an IP.
- Verify the exact attribute names of `confluent_schema_exporter` in the provider docs before writing HCL. Do not guess.

Verify:
```
confluent schema-registry exporter status describe bsnir-exporter-source-to-dest   # RUNNING
confluent schema-registry subject list --prefix ":*:"   # run in dest env
```
Expected in destination: `:.lsrc-<source-id>:bsnir-customers-value` and `:.lsrc-<source-id>:bsnir-orders-value`. **`bsnir-audit-value` must NOT appear.** If it does, stop and report.

### Step 3 — Evolution on the destination, visible on the source too

Interpretation (the owner should confirm): the imported context in the destination is read-only (IMPORT mode), so evolution on the destination must happen in the **destination default context**, and a **reverse exporter** carries it back to the source. If the owner meant something simpler (evolve in the source, see it in the destination), skip the reverse exporter and only register a new version in the source.

Terraform (behind `enable_evolution`):
1. Register `bsnir-customers-value` in the **destination default context**: v1 = the same schema as the source v1, then v2 = v1 plus one new optional field with a default (BACKWARD compatible).
2. Reverse exporter `bsnir-exporter-dest-to-source`, created on the destination SR, exporting only `bsnir-customers-value` to the source SR (destination key for the source SR).
3. Do not use `":*:"` on either exporter.

Verify:
```
confluent schema-registry schema describe ... (dest, default context)    # v1, v2
confluent schema-registry subject list --prefix ":*:"   # source env
```
Expected in source: `bsnir-customers-value` in its default context (untouched, the original) and `:.lsrc-<dest-id>:bsnir-customers-value` with v1 and v2. Show that the new field exists there.

Also show the one-way guarantee: `bsnir-orders-value` was never exported back.

Check that there is no loop: exporter statuses stay RUNNING, and subject counts stop growing after a few minutes.

### Step 4 — Prometheus + Grafana for exporter metrics

Local `docker compose` (names `bsnir-*`). No Terraform for the containers; Terraform creates only the metrics service account, its Cloud API key and the `MetricsViewer` role binding.

- The key must be **Cloud resource management** scoped. A Kafka-cluster-scoped key causes an authentication error (docs).
- Prometheus scrape job against `https://api.telemetry.confluent.cloud/v2/metrics/cloud/export` with basic auth (key as username, secret as password) and params `resource.schema_registry.id` for **both** registries. Render the config from a template using env vars; never write the secret into a committed file.
- Discover the real metric names instead of assuming:
  ```
  curl -u "$KEY:$SECRET" 'https://api.telemetry.confluent.cloud/v2/metrics/cloud/descriptors/metrics?resource_type=schema_registry'
  ```
  Include **every** metric related to exporters. At minimum: `exporter_tasks` (group by state and has_error), `exporter_starting_progress`, `schema_transfer_success_total`. Exporters run in the registry that owns them, so check which registry reports which metric.
- Grafana: provisioned Prometheus datasource and one dashboard `bsnir-schema-exporter` with panels for exporter state (RUNNING / PAUSED / FAILED), error flag, starting progress, and transfer rate. Pin image versions.
- The export endpoint returns only the latest data point and the Metrics API refreshes in one-minute steps, so set the scrape interval to 60s or more and expect a delay.

Verify: Prometheus target is UP, and the transfer counter moves after registering a new schema version.

## 7. Start and teardown scripts (required deliverable)

The owner wants **clean, orderly scripts** for starting the demo and for tearing it down. They are part of the deliverable, not an afterthought. Write them in Bash, with `set -euo pipefail`, shellcheck-clean, executable, and runnable from any directory (resolve the repo root from the script path).

### `scripts/start.sh`

```
./scripts/start.sh                 # run all four steps in order, pausing between steps
./scripts/start.sh --step 2        # run only step 2 (fails if step 1 is not done)
./scripts/start.sh --upto 3        # run steps 1..3
./scripts/start.sh --plan-only     # terraform plan only, change nothing
./scripts/start.sh --yes           # skip confirmation prompts (for rehearsals)
```

Behavior:
1. **Preflight, before touching anything:** `terraform`, `docker` and `docker compose`, `jq`, `curl` are installed; (credentials are prompted by Terraform, nothing to check); `.gitignore` covers state and secrets. Fail fast with a clear message listing everything that is missing.
2. **Confirm:** show the plan summary and ask before each `apply`, unless `--yes`.
3. **Pause between steps** so the owner can narrate the demo, with a one-line "what you should see now" message from `verify.sh`.
4. **Idempotent:** running it twice must not create duplicates or fail. Detect the current state (via `status.sh`) and skip what is done.
5. **Step gating:** step 2 refuses to run if step 1 is not verified, and so on. Steps map to the Terraform feature flags (`enable_schema_linking`, `enable_evolution`) plus `docker compose up` for step 4.
6. At the end print a short summary: environment IDs, SR cluster IDs, public SR endpoints, Grafana URL. **No secrets.**
7. Log to `./logs/start-<timestamp>.log` (gitignored). Redact secrets from logs.

### `scripts/teardown.sh`

```
./scripts/teardown.sh              # full teardown, asks for confirmation
./scripts/teardown.sh --monitoring-only   # just stop Prometheus + Grafana
./scripts/teardown.sh --step 3     # undo step 3 only (reverse exporter + dest schemas)
./scripts/teardown.sh --dry-run    # print what would be removed
./scripts/teardown.sh --yes
```

Order matters. Full teardown does, in this order:
1. `docker compose down -v` for the `bsnir-*` monitoring stack.
2. **Pause, then delete the exporters** (the docs describe pause-then-delete). Do this explicitly before Terraform, so a failed exporter does not block the destroy. Reverse exporter first, then the forward one.
3. `terraform destroy` for everything else (schemas, role bindings, API keys, service accounts, Schema Registry if Terraform owns it, environments).
4. **Verify nothing is left:** check that the Terraform state is empty and fail loudly if not. Print what is left and how to remove it by hand in the UI.
5. Remove local generated files (rendered Prometheus config, `logs/`, local Terraform state) only if the owner passes `--purge-local`.

Safety guards, all mandatory:
- **Only ever touch resources whose name starts with `bsnir-`.** Before any destructive action, read the environment names from Terraform output and abort if one does not match the prefix. Never use "delete all" CLI patterns.
- Print the exact list of environments about to be destroyed and require typing `destroy bsnir` to confirm (skipped only with `--yes`).
- Teardown must work even if only part of the demo was created (for example after a failed step 2). Use `status.sh` to detect state and skip what does not exist.
- Soft-deleted schemas: check whether subjects must be hard-deleted for the environment to be removable. Prefer `hard_delete = true` on the Terraform schema resources and verify it works.
- If Terraform state is lost or corrupt, do not guess. Stop and tell the owner which `bsnir-*` resources to delete manually, and give the CLI commands to list them.

### `scripts/status.sh`

Read-only. Prints for each step: not started / done / broken, based on live checks (environments, SR clusters, subject lists, exporter states, Prometheus target health). Used by `start.sh` and `teardown.sh`, and handy during the session.

### Acceptance test for the scripts

Before declaring the work finished, the agent must prove, and report to the owner, that:
1. `start.sh` from zero completes all four steps and `verify.sh` passes.
2. A second `start.sh` run changes nothing.
3. `teardown.sh` from the full state leaves zero `bsnir-*` resources.
4. `teardown.sh` also works from a partial state (stop after step 2, then tear down).
5. `--dry-run` and `--plan-only` really change nothing.

Remind the owner at the end of every session: billing continues until teardown is done.

## 8. Out of scope: private networking (optional extension)

Only if the owner asks. Rules from the docs:
- Exporter destination URL format: `https://<lsrc-id>.<region>.gcp.private.confluent.cloud`. The `gcp` segment is inferred from the AWS examples, so verify with `confluent schema-registry endpoint list`.
- No CCN, PNI or Multi-PLATT endpoints for Schema Linking between two Confluent Cloud registries.
- The owner's own private access to SR on GCP is only via Private Service Connect. Open question: whether the exporter itself needs any PSC on the owner's side or only the owner's clients do. Test it.
- The Stream Catalog endpoint stays public.

## 9. Open items to report back to the owner

- Result of the section 4 check (SR without Kafka cluster).
- Actual region of each Schema Registry.
- Which Terraform attributes were verified against the provider docs.
- Final metric list found in the descriptors.
- Anything that differed from the docs.
## 10. Decision log

- Section 4 result: `srcm/v3/clusters` is list/read only, `srcm/v2` create/regions ended 2025-05-03 (live: both `/regions` routes returned 404). Owner approved one Basic cluster per environment, no topics. Terraform waits for the auto-provisioned SR with `scripts/wait-sr.sh`.
- Contexts: the owner wants everything in the default context on both sides. Forward exporter uses `context_type = DEFAULT`, step 3 evolves `bsnir-customers-value` in the SOURCE and the exporter carries it. No reverse exporter, no `.lsrc-*` contexts, no context-prefixed role bindings. This replaces the bidirectional design in sections 2.3, 6 (steps 2-3) and 8. UNVERIFIED live: that `DEFAULT` behaves as documented.
- Step order (owner request): 1 setup, 2 monitoring, 3 schema linking, 4 upgrade (customers v2). This supersedes the numbering in section 6 (old steps 2 -> 3, 3 -> 4, 4 -> 2). Credentials: asked once, kept as `TF_VAR_*` in the terminal. Teardown removes schemas from state before `terraform destroy`, because hard-deleting them fails once the registry is gone.

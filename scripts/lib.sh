#!/usr/bin/env bash
# Shared helpers. Source this file; do not execute it.
# shellcheck shell=bash

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TF_DIR="$ROOT/terraform"
MON_DIR="$ROOT/monitoring"
FLAGS_FILE="$TF_DIR/flags.auto.tfvars"
PREFIX="bsnir-"
# Credentials: TF_VAR_confluent_cloud_api_key / TF_VAR_confluent_cloud_api_secret (see ensure_credentials).
YES="${YES:-0}"
DRY_RUN="${DRY_RUN:-0}"

mkdir -p "$ROOT/logs"
LOG_FILE="${LOG_FILE:-$ROOT/logs/$(basename "${0:-script}" .sh)-$(date +%Y%m%d-%H%M%S).log}"

_redact() { sed -E 's/((secret|password|token)[^ =:"]*["]?[ =:]+["]?)[A-Za-z0-9+\/=_-]{12,}/\1<redacted>/Ig'; }
_emit() { printf '%s\n' "$*" | tee -a "$LOG_FILE" >&2; }
log()  { _emit "[$(date +%H:%M:%S)] $*" ; }
warn() { _emit "[$(date +%H:%M:%S)] WARN: $*"; }
die()  { _emit "[$(date +%H:%M:%S)] ERROR: $*"; exit 1; }

confirm() { # confirm "question" [exact-phrase]
  [[ "$YES" == 1 ]] && return 0
  local ans phrase="${2:-}"
  if [[ -n "$phrase" ]]; then
    read -r -p "$1 Type '$phrase' to continue: " ans; [[ "$ans" == "$phrase" ]]
  else
    read -r -p "$1 [y/N] " ans; [[ "$ans" =~ ^[Yy]$ ]]
  fi
}

pause_step() { [[ "$YES" == 1 ]] || read -r -p "-- narrate, then press Enter to continue --" _; }

version_ge() { [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" == "$2" ]]; }

preflight() {
  local missing=()
  local t
  for t in terraform docker jq curl envsubst; do command -v "$t" >/dev/null || missing+=("$t not installed"); done
  if command -v docker >/dev/null && ! docker compose version >/dev/null 2>&1; then missing+=("docker compose plugin missing"); fi
  local p
  for p in '*.tfstate' '*.tfvars' 'logs/'; do
    grep -qxF "$p" "$ROOT/.gitignore" || missing+=(".gitignore lacks $p")
  done
  if ((${#missing[@]})); then
    printf 'Preflight failed:\n' >&2; printf '  - %s\n' "${missing[@]}" >&2; exit 1
  fi
}

# ensure_credentials: Terraform reads the inputs in terraform/inputs.tf from TF_VAR_* env vars, so once they are
# set Terraform never prompts. If they are missing, ask once (hidden input) and export them for this run.
ensure_credentials() {
  if [[ -z "${TF_VAR_confluent_cloud_api_key:-}" || -z "${TF_VAR_confluent_cloud_api_secret:-}" ]]; then
    [[ -t 0 ]] || die "Credentials missing. Run: source ./scripts/login.sh"
    local k s
    printf 'Confluent Cloud API key: '; read -r k
    printf 'Confluent Cloud API secret (hidden): '; read -r -s s; echo
    [[ -n "$k" && -n "$s" ]] || die "API key and secret must not be empty."
    export TF_VAR_confluent_cloud_api_key="$k" TF_VAR_confluent_cloud_api_secret="$s"
    warn "Credentials set for this run only. To keep them for the next steps: source ./scripts/login.sh"
  fi
}

# step_init "$@": used by step1-4.sh so each can be run on its own (supports --yes).
step_init() {
  local a; for a in "$@"; do [[ "$a" == --yes ]] && YES=1; done
  export YES LOG_FILE
  preflight
}

tf() { terraform -chdir="$TF_DIR" "$@"; }
tf_init() { [[ -d "$TF_DIR/.terraform" ]] || tf init -input=false >>"$LOG_FILE" 2>&1; }
tfout() { tf output -raw "$1" 2>/dev/null || true; }
have_state() { [[ -n "$(tf state list 2>/dev/null | head -1)" ]]; }

flag_get() { grep -Eq "^$1 *= *true" "$FLAGS_FILE" 2>/dev/null && echo true || echo false; }
flag_set() { # flag_set name true|false
  local sl el; sl="$(flag_get enable_schema_linking)"; el="$(flag_get enable_evolution)"
  [[ "$1" == enable_schema_linking ]] && sl="$2"
  [[ "$1" == enable_evolution ]] && el="$2"
  printf 'enable_schema_linking = %s\nenable_evolution = %s\n' "$sl" "$el" >"$FLAGS_FILE"
}

tf_apply() {
  ensure_credentials
  tf_init
  # Always -auto-approve: Terraform prints the plan but does not ask for a "yes" confirmation. Billing starts as soon as this runs.
  tf apply -auto-approve "$@"
}

# --- live lookups ---------------------------------------------------------------------------
src_env() { tfout source_environment_id; }
dst_env() { tfout dest_environment_id; }
src_sr()  { tfout source_sr_id; }
dst_sr()  { tfout dest_sr_id; }

# Schema Registry REST calls with the SR keys from Terraform outputs (no CLI). which = src|dst
sr_api() { # sr_api <src|dst> <path> [curl args]
  local w="$1" p="$2"; shift 2
  local pre; [[ "$w" == src ]] && pre=source || pre=dest
  local ep key sec
  ep="$(tfout "${pre}_sr_endpoint")"; key="$(tfout "${pre}_sr_key_id")"; sec="$(tfout "${pre}_sr_key_secret")"
  [[ -n "$ep" && -n "$key" ]] || return 1
  printf 'user = "%s:%s"\n' "$key" "$sec" | curl -fsS -K - "$@" "$ep$p"
}
subjects() { # subjects <src|dst> [prefix]   (prefix ':*:' = all contexts)
  if [[ -n "${2:-}" ]]; then sr_api "$1" "/subjects?subjectPrefix=$(jq -rn --arg p "$2" '$p|@uri')" 2>/dev/null | jq -r '.[]' 2>/dev/null
  else sr_api "$1" "/subjects" 2>/dev/null | jq -r '.[]' 2>/dev/null; fi
}
exporter_state() { # exporter_state <name> <src|dst>; prints RUNNING/PAUSED/... or MISSING
  local out
  out="$(sr_api "$2" "/exporters/$1/status" 2>/dev/null)" || { echo MISSING; return; }
  jq -r '.state // "UNKNOWN"' <<<"$out" | tr '[:lower:]' '[:upper:]'
}

assert_bsnir() { # abort if any given name lacks the prefix
  local n; for n in "$@"; do [[ "$n" == "$PREFIX"* ]] || die "Refusing: '$n' does not start with $PREFIX"; done
}

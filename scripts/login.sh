#!/usr/bin/env bash
# Usage (must be SOURCED so the variables stay in your terminal):  source ./scripts/login.sh
# Asks once for the Confluent Cloud API key and secret and exports them as the Terraform inputs
# declared in terraform/inputs.tf. Nothing is written to disk. Works in bash and zsh.
printf 'Confluent Cloud API key: '; read -r _k
printf 'Confluent Cloud API secret (hidden): '; read -r -s _s; echo
if [ -n "$_k" ] && [ -n "$_s" ]; then
  export TF_VAR_confluent_cloud_api_key="$_k" TF_VAR_confluent_cloud_api_secret="$_s"
  echo "Credentials set in this terminal (TF_VAR_confluent_cloud_api_key / _secret)."
else
  echo "Empty value, nothing set." >&2
fi
unset _k _s

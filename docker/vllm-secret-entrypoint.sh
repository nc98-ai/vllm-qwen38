#!/bin/sh
set -eu

api_key_file="${VLLM_API_KEY_FILE:-/run/secrets/vllm_api_key}"

if [ ! -s "${api_key_file}" ]; then
  echo "Missing or empty vLLM API key file: ${api_key_file}" >&2
  exit 1
fi

VLLM_API_KEY="$(cat "${api_key_file}")"
export VLLM_API_KEY

exec vllm serve "$@"

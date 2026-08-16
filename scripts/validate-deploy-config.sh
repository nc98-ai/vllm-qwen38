#!/usr/bin/env bash
set -Eeuo pipefail

EXPECTED_MODEL_NAME="Qwen/Qwen3.8-27B-FP8"

fail() {
  printf '[config] ERROR: %s\n' "$*" >&2
  exit 1
}

for name in \
  ENV_NAME \
  NETWORK_NAME \
  MODEL_NAME \
  MODEL_REVISION \
  TENSOR_PARALLEL_SIZE \
  MAX_MODEL_LEN \
  GPU_MEMORY_UTILIZATION \
  VLLM_HTTPS_HOST_PORT \
  VLLM_BIND_ADDRESS \
  HF_CACHE_VOLUME_NAME
do
  [[ -n "${!name:-}" ]] || fail "${name} is required"
done

[[ "${ENV_NAME}" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || fail "ENV_NAME contains unsupported characters"
[[ "${NETWORK_NAME}" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || fail "NETWORK_NAME contains unsupported characters"
[[ "${HF_CACHE_VOLUME_NAME}" =~ ^[A-Za-z0-9][A-Za-z0-9_.-]*$ ]] || fail "HF_CACHE_VOLUME_NAME contains unsupported characters"
[[ "${MODEL_NAME}" == "${EXPECTED_MODEL_NAME}" ]] || fail "MODEL_NAME must be ${EXPECTED_MODEL_NAME}"
[[ "${MODEL_REVISION}" =~ ^[A-Za-z0-9._/-]+$ ]] || fail "MODEL_REVISION contains unsupported characters"
[[ "${TENSOR_PARALLEL_SIZE}" =~ ^[1-9][0-9]*$ ]] || fail "TENSOR_PARALLEL_SIZE must be a positive integer"
[[ "${MAX_MODEL_LEN}" =~ ^[1-9][0-9]*$ ]] || fail "MAX_MODEL_LEN must be a positive integer"
[[ "${VLLM_HTTPS_HOST_PORT}" =~ ^[0-9]+$ ]] || fail "VLLM_HTTPS_HOST_PORT must be an integer"
(( VLLM_HTTPS_HOST_PORT >= 1 && VLLM_HTTPS_HOST_PORT <= 65535 )) || fail "VLLM_HTTPS_HOST_PORT must be between 1 and 65535"

awk -v value="${GPU_MEMORY_UTILIZATION}" 'BEGIN { exit !(value ~ /^[0-9]+([.][0-9]+)?$/ && value > 0 && value < 1) }' \
  || fail "GPU_MEMORY_UTILIZATION must be greater than 0 and lower than 1"

awk -F. 'NF != 4 { exit 1 } { for (i = 1; i <= 4; i++) if ($i !~ /^[0-9]+$/ || $i < 0 || $i > 255) exit 1 }' <<< "${VLLM_BIND_ADDRESS}" \
  || fail "VLLM_BIND_ADDRESS must be a valid IPv4 address"

printf '[config] Deployment configuration is valid\n'

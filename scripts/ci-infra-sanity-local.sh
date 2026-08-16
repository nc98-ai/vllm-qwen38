#!/usr/bin/env bash
set -Eeuo pipefail

# Local equivalent of CI infra checks.
# This script is intentionally non-destructive:
# - no compose up/down
# - no container removal
# - only lint/config checks and local fixture generation

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

usage() {
  cat <<'EOF'
Usage: bash scripts/ci-infra-sanity-local.sh

Options:
  --help, -h            Show this help and exit.
EOF
}

if [[ "$#" -gt 0 ]]; then
  case "$1" in
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "Unknown option: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
fi

log() {
  printf '[ci-local] %s\n' "$*"
}

require_cmd() {
  local cmd="$1"
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    printf 'Missing required command: %s\n' "${cmd}" >&2
    return 1
  fi
}

run_shellcheck() {
  local -a files=("$@")
  if [[ "${#files[@]}" -eq 0 ]]; then
    return 0
  fi

  if command -v shellcheck >/dev/null 2>&1; then
    shellcheck "${files[@]}"
    return 0
  fi

  log "shellcheck not found locally, using containerized shellcheck"
  "${ENGINE}" run --rm -v "${ROOT_DIR}:/work:Z" -w /work \
    docker.io/koalaman/shellcheck-alpine:stable \
    shellcheck "${files[@]}"
}

run_yamllint() {
  local config="{extends: default, rules: {line-length: disable, truthy: disable, trailing-spaces: disable, document-start: disable, comments-indentation: disable, new-line-at-end-of-file: disable}}"
  if command -v yamllint >/dev/null 2>&1; then
    yamllint -d "${config}" .github/workflows docker/docker-compose-vllm.yml
    return 0
  fi

  log "yamllint not found locally, using containerized yamllint"
  "${ENGINE}" run --rm -v "${ROOT_DIR}:/work:Z" -w /work \
    docker.io/cytopia/yamllint:latest \
    -d "${config}" .github/workflows docker/docker-compose-vllm.yml
}

print_install_hints() {
  cat >&2 <<'EOF'
Install hints:
- Debian/Ubuntu:
  sudo apt-get update && sudo apt-get install -y gettext-base shellcheck yamllint
- RHEL/Rocky/Fedora:
  sudo dnf install -y gettext ShellCheck yamllint
- Arch:
  sudo pacman -S --needed shellcheck yamllint gettext

If yamllint is unavailable in your package manager:
  python3 -m pip install --user yamllint
EOF
}

if command -v docker >/dev/null 2>&1; then
  ENGINE="docker"
elif command -v podman >/dev/null 2>&1; then
  ENGINE="podman"
else
  echo "Missing container engine: docker or podman is required." >&2
  exit 1
fi

missing=0
for cmd in envsubst find openssl; do
  if ! require_cmd "${cmd}"; then
    missing=1
  fi
done

if [[ "${missing}" -ne 0 ]]; then
  print_install_hints
  exit 1
fi

if [[ "${ENGINE}" == "docker" ]]; then
  COMPOSE_CMD=(docker compose)
else
  COMPOSE_CMD=(podman compose)
fi

log "ShellCheck"
mapfile -t shell_files < <(find . -type f -name "*.sh" \
  -not -path "./actions-runner/*" \
  -not -path "./actions-runner/**")
run_shellcheck "${shell_files[@]}"

log "YAML lint"
run_yamllint

log "Configuration consistency"
bash scripts/ci-config-consistency.sh

log "Compose config validation"
ENV_NAME=ci \
NETWORK_NAME=vllm-qwen38-network-ci \
MODEL_REVISION=main \
MODEL_NAME=Qwen/Qwen3.8-27B-FP8 \
TENSOR_PARALLEL_SIZE=1 \
MAX_MODEL_LEN=131072 \
GPU_MEMORY_UTILIZATION=0.6 \
VLLM_HTTPS_HOST_PORT=4446 \
VLLM_BIND_ADDRESS=127.0.0.1 \
HF_CACHE_VOLUME_NAME=vllm-qwen38-huggingface-cache \
bash scripts/validate-deploy-config.sh

ENV_NAME=ci \
NETWORK_NAME=vllm-qwen38-network-ci \
MODEL_REVISION=main \
MODEL_NAME=Qwen/Qwen3.8-27B-FP8 \
TENSOR_PARALLEL_SIZE=1 \
MAX_MODEL_LEN=131072 \
GPU_MEMORY_UTILIZATION=0.6 \
VLLM_HTTPS_HOST_PORT=4446 \
VLLM_BIND_ADDRESS=127.0.0.1 \
HF_CACHE_VOLUME_NAME=vllm-qwen38-huggingface-cache \
"${COMPOSE_CMD[@]}" -f docker/docker-compose-vllm.yml config -q

log "Runtime secret preparation"
tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

(
  cd "${tmp_dir}"
  bash "${ROOT_DIR}/docker/certs/generate-selfsigned-cert.sh" >/dev/null
)

certs_dir="${tmp_dir}/secrets"
for required in VLLM_SSL_KEY VLLM_SSL_CERT VLLM_SSL_FULLCHAIN; do
  if [[ ! -s "${certs_dir}/${required}" ]]; then
    echo "Missing generated TLS file: ${required}" >&2
    exit 1
  fi
done

RUNTIME_DIR="${tmp_dir}/runtime"
mkdir -p "${RUNTIME_DIR}"
export RUNTIME_DIR
VLLM_API_KEY="ci-local-api-key" \
VLLM_SSL_KEY="$(cat "${certs_dir}/VLLM_SSL_KEY")" \
VLLM_SSL_CERT="$(cat "${certs_dir}/VLLM_SSL_CERT")" \
VLLM_SSL_FULLCHAIN="$(cat "${certs_dir}/VLLM_SSL_FULLCHAIN")" \
bash scripts/prepare-runtime-secrets.sh

for required in \
  "${RUNTIME_DIR}/vllm_api_key.txt" \
  "${RUNTIME_DIR}/vllm-secret-entrypoint.sh" \
  "${RUNTIME_DIR}/secrets/VLLM_SSL_KEY" \
  "${RUNTIME_DIR}/secrets/VLLM_SSL_CERT" \
  "${RUNTIME_DIR}/secrets/VLLM_SSL_FULLCHAIN"
do
  if [[ ! -s "${required}" ]]; then
    echo "Missing runtime artifact: ${required}" >&2
    exit 1
  fi
done

log "Quadlet rendering"
# shellcheck disable=SC2016
quadlet_subst_vars="$(printf '%s' '${ENV_NAME} ${NETWORK_NAME} ${MODEL_NAME} ${MODEL_REVISION} ${TENSOR_PARALLEL_SIZE} ${MAX_MODEL_LEN} ${GPU_MEMORY_UTILIZATION} ${VLLM_HTTPS_HOST_PORT} ${VLLM_BIND_ADDRESS} ${RUNTIME_DIR} ${HF_CACHE_VOLUME_NAME}')"
rendered_quadlet_dir="${tmp_dir}/quadlets"
rendered_quadlet="${rendered_quadlet_dir}/vllm-qwen38-ci.container"
rendered_network="${rendered_quadlet_dir}/vllm-qwen38-ci.network"
mkdir -p "${rendered_quadlet_dir}"
ENV_NAME=ci \
NETWORK_NAME=vllm-qwen38-network-ci \
MODEL_REVISION=main \
MODEL_NAME=Qwen/Qwen3.8-27B-FP8 \
TENSOR_PARALLEL_SIZE=1 \
MAX_MODEL_LEN=131072 \
GPU_MEMORY_UTILIZATION=0.6 \
VLLM_HTTPS_HOST_PORT=4446 \
VLLM_BIND_ADDRESS=127.0.0.1 \
RUNTIME_DIR="${RUNTIME_DIR}" \
HF_CACHE_VOLUME_NAME=vllm-qwen38-huggingface-cache \
envsubst "${quadlet_subst_vars}" \
  < docker/quadlets/vllm-qwen38.container.template >"${rendered_quadlet}"

ENV_NAME=ci \
NETWORK_NAME=vllm-qwen38-network-ci \
envsubst "${quadlet_subst_vars}" \
  < docker/quadlets/vllm-qwen38.network.template >"${rendered_network}"

# shellcheck disable=SC2016
if grep -Fq '${' "${rendered_quadlet}"; then
  echo "Unresolved variable remains in rendered Quadlet: ${rendered_quadlet}" >&2
  exit 1
fi

for expected in \
  'Volume=vllm-qwen38-huggingface-cache:/root/.cache/huggingface:rw' \
  '--enable-auto-tool-choice' \
  '--tool-call-parser qwen3_xml' \
  '--tensor-parallel-size 1' \
  '--max-model-len 131072'
do
  if ! grep -Fq -- "${expected}" "${rendered_quadlet}"; then
    echo "Missing rendered Quadlet value: ${expected}" >&2
    exit 1
  fi
done

quadlet_generator="/usr/lib/systemd/user-generators/podman-user-generator"
if [[ -x "${quadlet_generator}" ]]; then
  QUADLET_UNIT_DIRS="${rendered_quadlet_dir}" \
    "${quadlet_generator}" --user --dryrun >/dev/null
fi

log "All checks passed. No running service was stopped or redeployed."

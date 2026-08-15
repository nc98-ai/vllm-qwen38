#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"

fail() {
  printf '[ci-consistency] ERREUR: %s\n' "$*" >&2
  exit 1
}

check_contains() {
  local file="$1"
  local pattern="$2"
  local description="$3"
  if ! grep -Fq -- "${pattern}" "${file}"; then
    fail "${description} (manquant: ${pattern} dans ${file})"
  fi
}

check_not_contains() {
  local file="$1"
  local pattern="$2"
  local description="$3"
  if grep -Fq -- "${pattern}" "${file}"; then
    fail "${description} (interdit trouve: ${pattern} dans ${file})"
  fi
}

legacy_upper_prefix="$(printf '\116\107\111\116\130')"
legacy_lower_name="$(printf '\156\147\151\156\170')"
compose_https_mapping="\"\${VLLM_HTTPS_HOST_PORT:-443}:443\""

check_contains "docker/docker-compose-vllm.yml" "${compose_https_mapping}" \
  "Le compose doit exposer directement le port HTTPS de vLLM"
check_contains "docker/quadlets/vllm-qwen.container.template" "PublishPort=\${VLLM_HTTPS_HOST_PORT}:443" \
  "Le quadlet vLLM doit exposer directement le port HTTPS"
check_contains "docker/docker-compose-vllm.yml" "--ssl-keyfile" \
  "Le compose doit activer TLS directement sur vLLM"
check_contains "docker/quadlets/vllm-qwen.container.template" "--ssl-keyfile" \
  "Le quadlet doit activer TLS directement sur vLLM"

for flag in \
  '--language-model-only' \
  '--reasoning-parser' \
  '--default-chat-template-kwargs' \
  '--tensor-parallel-size' \
  '--gpu-memory-utilization' \
  '--max-model-len' \
  '--kv-cache-dtype'
do
  check_contains "docker/docker-compose-vllm.yml" "${flag}" \
    "Les options de demarrage vLLM du compose doivent rester alignees"
  check_contains "docker/quadlets/vllm-qwen.container.template" "${flag}" \
    "Les options de demarrage vLLM du quadlet doivent rester alignees"
done

for file in \
  "docker/docker-compose-vllm.yml" \
  ".github/workflows/deploy-self-hosted.yml" \
  ".github/workflows/deploy-self-hosted.quadlet.yml" \
  "README.md" \
  "docs/FONCTIONNEL.md" \
  "docs/DEVELOPPEMENT.md" \
  "docs/SECURITE.md"
do
  check_not_contains "${file}" "${legacy_upper_prefix}" \
    "Le fichier ${file} ne doit plus contenir l'ancien prefixe de variables du proxy"
done

for file in \
  "docs/FONCTIONNEL.md" \
  "docs/DEVELOPPEMENT.md" \
  "docs/SECURITE.md"
do
  check_not_contains "${file}" "${legacy_lower_name}" \
    "Le fichier ${file} ne doit plus contenir le nom de l'ancien proxy"
done

check_contains "README.md" '"model": "Qwen/Qwen3.8-27B-FP8"' \
  "L'exemple de completion du README doit utiliser le modele de reference du projet"
check_contains "docs/FONCTIONNEL.md" '"model": "Qwen/Qwen3.8-27B-FP8"' \
  "L'exemple de completion de la documentation fonctionnelle doit utiliser le modele de reference du projet"
check_not_contains "README.md" "Qwen/Qwen3-4B" \
  "Le README ne doit pas melanger des exemples de modele legacy"
check_not_contains "docs/FONCTIONNEL.md" "Qwen/Qwen3-4B" \
  "La documentation fonctionnelle ne doit pas melanger des exemples de modele legacy"

printf '[ci-consistency] OK - Verification de coherence reussie\n'

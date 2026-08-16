#!/usr/bin/env bash
# shellcheck disable=SC2016 # Les motifs controles contiennent des variables litterales.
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
compose_https_mapping="\"\${VLLM_BIND_ADDRESS:-127.0.0.1}:\${VLLM_HTTPS_HOST_PORT:-4446}:443\""

check_contains "docker/docker-compose-vllm.yml" "${compose_https_mapping}" \
  "Le compose doit exposer directement le port HTTPS de vLLM"
check_contains "docker/quadlets/vllm-qwen38.container.template" "PublishPort=\${VLLM_BIND_ADDRESS}:\${VLLM_HTTPS_HOST_PORT}:443" \
  "Le quadlet vLLM doit exposer directement le port HTTPS"
check_contains "docker/docker-compose-vllm.yml" "image: vllm/vllm-openai:qwen38-x86_64-cu130" \
  "Le compose doit rester aligne sur l'image vLLM actuellement validee"
check_contains "docker/docker-compose-vllm.yml" "--ssl-keyfile" \
  "Le compose doit activer TLS directement sur vLLM"
check_contains "docker/quadlets/vllm-qwen38.container.template" "--ssl-keyfile" \
  "Le quadlet doit activer TLS directement sur vLLM"
check_contains "docker/docker-compose-vllm.yml" "/usr/local/bin/vllm-secret-entrypoint.sh" \
  "Le compose doit passer par le wrapper de secrets runtime"
check_contains "docker/quadlets/vllm-qwen38.container.template" "Entrypoint=/usr/local/bin/vllm-secret-entrypoint.sh" \
  "Le quadlet doit passer par le wrapper de secrets runtime"
check_contains "docker/vllm-secret-entrypoint.sh" "export VLLM_API_KEY" \
  "Le wrapper runtime doit exporter VLLM_API_KEY pour vLLM"
check_not_contains "docker/docker-compose-vllm.yml" "VLLM_SSL_CERT_FILE" \
  "Le compose ne doit pas utiliser une variable TLS runtime non prise en charge"
check_not_contains "docker/docker-compose-vllm.yml" "VLLM_SSL_KEY_FILE" \
  "Le compose ne doit pas utiliser une variable TLS runtime non prise en charge"
check_not_contains "docker/quadlets/vllm-qwen38.container.template" "VLLM_SSL_CERT_FILE" \
  "Le quadlet ne doit pas utiliser une variable TLS runtime non prise en charge"
check_not_contains "docker/quadlets/vllm-qwen38.container.template" "VLLM_SSL_KEY_FILE" \
  "Le quadlet ne doit pas utiliser une variable TLS runtime non prise en charge"

for flag in \
  '--language-model-only' \
  '--reasoning-parser' \
  '--enable-auto-tool-choice' \
  '--tool-call-parser' \
  '--default-chat-template-kwargs' \
  '--tensor-parallel-size' \
  '--gpu-memory-utilization' \
  '--max-model-len' \
  '--kv-cache-dtype'
do
  check_contains "docker/docker-compose-vllm.yml" "${flag}" \
    "Les options de demarrage vLLM du compose doivent rester alignees"
  check_contains "docker/quadlets/vllm-qwen38.container.template" "${flag}" \
    "Les options de demarrage vLLM du quadlet doivent rester alignees"
done

check_contains "docker/docker-compose-vllm.yml" 'name: ${HF_CACHE_VOLUME_NAME:-vllm-qwen38-huggingface-cache}' \
  "Le compose doit utiliser le volume nomme valide pour le cache Hugging Face"
check_contains "docker/quadlets/vllm-qwen38.container.template" 'Volume=${HF_CACHE_VOLUME_NAME}:/root/.cache/huggingface:rw' \
  "Le quadlet doit utiliser le meme volume nomme pour le cache Hugging Face"
check_not_contains ".github/workflows/deploy-self-hosted.yml" 'HF_CACHE_DIR=' \
  "Le workflow compose ne doit pas remplacer le volume nomme par un bind mount"
check_not_contains ".github/workflows/deploy-self-hosted.quadlet.yml" 'HF_CACHE_DIR=' \
  "Le workflow quadlet ne doit pas remplacer le volume nomme par un bind mount"
check_contains ".github/workflows/ci-infra-sanity.yml" 'bash scripts/ci-infra-sanity-local.sh' \
  "La CI GitHub doit executer la meme suite que la CI locale"
check_contains "scripts/ci-infra-sanity-local.sh" 'TENSOR_PARALLEL_SIZE=1' \
  "La CI locale doit refleter le deploiement valide sur un GPU"
check_contains "scripts/ci-infra-sanity-local.sh" 'MAX_MODEL_LEN=131072' \
  "La CI locale doit refleter la longueur de contexte validee"
check_contains ".github/workflows/deploy-self-hosted.yml" 'systemctl --user disable --now "$unit"' \
  "Le workflow compose doit arreter les anciennes unites Quadlet"
check_contains ".github/workflows/deploy-self-hosted.quadlet.yml" 'podman rm -f "vllm_qwen38-${ENV_NAME}"' \
  "Le workflow quadlet doit supprimer un ancien conteneur Compose"
check_contains ".github/workflows/deploy-self-hosted.yml" 'group: deploy-vllm-qwen38-${{ inputs.target_env }}' \
  "Le workflow compose doit serialiser les deploiements par environnement"
check_contains ".github/workflows/deploy-self-hosted.quadlet.yml" 'group: deploy-vllm-qwen38-${{ inputs.target_env }}' \
  "Le workflow quadlet doit partager le verrou de deploiement"
check_contains ".github/workflows/ci-workflow-lint.yml" 'uses: docker://rhysd/actionlint:1.7.11' \
  "Le lint des workflows doit utiliser une version explicite d'actionlint"
check_not_contains ".github/workflows/ci-security.yml" 'upload: never' \
  "CodeQL doit publier ses resultats quand l'analyse est active"
check_contains "README.md" 'MAX_MODEL_LEN=131072' \
  "Le README doit documenter la longueur de contexte validee"
check_contains "README.md" 'vllm-qwen38-huggingface-cache' \
  "Le README doit documenter le volume de cache partage"
check_contains "README.md" 'CODEX_EXPECT_AUTH_REQUIRED=0' \
  "Le README doit documenter le controle d'authentification du test Codex"
check_contains "scripts/test-codex-vibecoding.sh" 'attendu 401 ou 403' \
  "Le test Codex doit verifier le refus des requetes sans cle"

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
check_not_contains "README.md" "env-developpement" \
  "Le README ne doit pas contenir une ref GitHub Actions obsolete"
check_not_contains "README.md" "ENV_DEV-OPTNC" \
  "Le README ne doit pas contenir un environnement de deploiement obsolete"
check_not_contains "docs/DEVELOPPEMENT.md" "vllm_qwen-<ENV_NAME>" \
  "La documentation de developpement doit referencer le nom de conteneur qwen38"

printf '[ci-consistency] OK - Verification de coherence reussie\n'

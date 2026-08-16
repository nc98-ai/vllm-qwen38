#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

usage() {
  cat <<'EOF'
Usage:
  bash scripts/test-codex-vibecoding.sh https://litellm.example.test/v1

The LiteLLM base URL can also be supplied with LITELLM_BASE_URL.

Environment variables:
  LITELLM_API_KEY                 Virtual key value.
  LITELLM_API_KEY_FILE            Virtual key file (default: secrets/litellm_vk.txt).
  CODEX_MODEL_NAME                Model exposed by LiteLLM (default: MODEL_NAME from docker/.env).
  CODEX_CONTEXT_TEST_TOKENS       Approximate long-context test size (default: 16384, 0 to skip).
  CODEX_REQUEST_TIMEOUT           Per-request timeout in seconds (default: 600).
  CODEX_CONNECT_TIMEOUT           Connection timeout in seconds (default: 15).
  CODEX_EXPECT_AUTH_REQUIRED=0    Skip the rejection test for requests without a key.
  CODEX_ALLOW_INSECURE_TLS=1      Allow an untrusted TLS certificate (not recommended).
  LITELLM_CA_CERT                 CA certificate used to validate the LiteLLM endpoint.
EOF
}

log() {
  printf '[codex-test] %s\n' "$*"
}

pass() {
  PASS_COUNT=$((PASS_COUNT + 1))
  printf '[codex-test] PASS: %s\n' "$*"
}

die() {
  printf '[codex-test] FAIL: %s\n' "$*" >&2
  exit 1
}

require_cmd() {
  local cmd="$1"
  command -v "${cmd}" >/dev/null 2>&1 || die "commande requise absente: ${cmd}"
}

show_response_on_error() {
  local response_file="$1"
  if [[ -s "${response_file}" ]]; then
    printf '%s\n' '--- reponse du serveur ---' >&2
    head -c 4000 "${response_file}" >&2
    printf '\n%s\n' '--- fin de la reponse ---' >&2
  fi
}

post_json() {
  local payload_file="$1"
  local response_file="$2"
  local label="$3"

  if ! curl "${CURL_COMMON[@]}" \
    -H 'Content-Type: application/json' \
    --data-binary "@${payload_file}" \
    "${RESPONSES_URL}" \
    -o "${response_file}"
  then
    show_response_on_error "${response_file}"
    die "${label}: echec HTTP"
  fi

  if ! jq -e '.object == "response" and (.error == null)' "${response_file}" >/dev/null; then
    show_response_on_error "${response_file}"
    die "${label}: reponse Responses API invalide"
  fi
}

extract_output_text() {
  local response_file="$1"
  jq -r '[.output[]? | select(.type == "message") | .content[]? | select(.type == "output_text") | .text] | join("\n")' \
    "${response_file}"
}

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  usage
  exit 0
fi

if [[ "$#" -gt 1 ]]; then
  usage >&2
  exit 2
fi

require_cmd curl
require_cmd jq
require_cmd awk
require_cmd head

PASS_COUNT=0
BASE_URL="${LITELLM_BASE_URL:-${1:-}}"
[[ -n "${BASE_URL}" ]] || die "URL LiteLLM absente; passe-la en argument ou via LITELLM_BASE_URL"

if [[ "${BASE_URL}" != http://* && "${BASE_URL}" != https://* ]]; then
  BASE_URL="https://${BASE_URL}"
fi
BASE_URL="${BASE_URL%/}"
if [[ "${BASE_URL}" != */v1 ]]; then
  BASE_URL="${BASE_URL}/v1"
fi

CURL_TLS_ARGS=()
case "${BASE_URL}" in
  https://*)
    if [[ -n "${LITELLM_CA_CERT:-}" ]]; then
      [[ -s "${LITELLM_CA_CERT}" ]] || die "certificat CA introuvable: ${LITELLM_CA_CERT}"
      CURL_TLS_ARGS+=(--cacert "${LITELLM_CA_CERT}")
    elif [[ "${CODEX_ALLOW_INSECURE_TLS:-0}" == "1" ]]; then
      log "ATTENTION: validation du certificat TLS desactivee"
      CURL_TLS_ARGS+=(--insecure)
    fi
    ;;
  http://*)
    die "HTTP non chiffre refuse; utilise une URL HTTPS"
    ;;
esac

API_KEY_FILE="${LITELLM_API_KEY_FILE:-${ROOT_DIR}/secrets/litellm_vk.txt}"
if [[ -n "${LITELLM_API_KEY:-}" ]]; then
  API_KEY="${LITELLM_API_KEY}"
else
  [[ -s "${API_KEY_FILE}" ]] || die "virtual key absente: ${API_KEY_FILE}"
  API_KEY="$(<"${API_KEY_FILE}")"
fi
[[ -n "${API_KEY}" ]] || die "virtual key vide"

MODEL="${CODEX_MODEL_NAME:-${MODEL_NAME:-}}"
if [[ -z "${MODEL}" && -f "${ROOT_DIR}/docker/.env" ]]; then
  MODEL="$(sed -n 's/^MODEL_NAME=//p' "${ROOT_DIR}/docker/.env" | tail -n 1)"
fi
[[ -n "${MODEL}" ]] || die "modele absent; configure CODEX_MODEL_NAME"

REQUEST_TIMEOUT="${CODEX_REQUEST_TIMEOUT:-600}"
CONNECT_TIMEOUT="${CODEX_CONNECT_TIMEOUT:-15}"
CONTEXT_TEST_TOKENS="${CODEX_CONTEXT_TEST_TOKENS:-16384}"
EXPECT_AUTH_REQUIRED="${CODEX_EXPECT_AUTH_REQUIRED:-1}"
[[ "${REQUEST_TIMEOUT}" =~ ^[1-9][0-9]*$ ]] || die "CODEX_REQUEST_TIMEOUT doit etre un entier positif"
[[ "${CONNECT_TIMEOUT}" =~ ^[1-9][0-9]*$ ]] || die "CODEX_CONNECT_TIMEOUT doit etre un entier positif"
[[ "${CONTEXT_TEST_TOKENS}" =~ ^[0-9]+$ ]] || die "CODEX_CONTEXT_TEST_TOKENS doit etre un entier positif ou nul"
[[ "${EXPECT_AUTH_REQUIRED}" =~ ^[01]$ ]] || die "CODEX_EXPECT_AUTH_REQUIRED doit valoir 0 ou 1"

RESPONSES_URL="${BASE_URL}/responses"
MODELS_URL="${BASE_URL}/models"
CURL_COMMON=(
  --fail-with-body
  --silent
  --show-error
  --connect-timeout "${CONNECT_TIMEOUT}"
  --max-time "${REQUEST_TIMEOUT}"
  -H "Authorization: Bearer ${API_KEY}"
  "${CURL_TLS_ARGS[@]}"
)

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

log "endpoint: ${BASE_URL}"
log "modele: ${MODEL}"

if [[ "${EXPECT_AUTH_REQUIRED}" == "1" ]]; then
  if ! unauth_status="$(curl \
    --silent \
    --show-error \
    --connect-timeout "${CONNECT_TIMEOUT}" \
    --max-time "${REQUEST_TIMEOUT}" \
    "${CURL_TLS_ARGS[@]}" \
    -o /dev/null \
    -w '%{http_code}' \
    "${MODELS_URL}")"
  then
    die "authentification: impossible de joindre /models sans cle"
  fi
  if [[ "${unauth_status}" != "401" && "${unauth_status}" != "403" ]]; then
    die "authentification: /models sans cle retourne HTTP ${unauth_status}, attendu 401 ou 403"
  fi
  pass "requete sans virtual key refusee (HTTP ${unauth_status})"
else
  log "SKIP: controle du refus sans authentification desactive"
fi

models_response="${TMP_DIR}/models.json"
if ! curl "${CURL_COMMON[@]}" "${MODELS_URL}" -o "${models_response}"; then
  show_response_on_error "${models_response}"
  die "authentification ou route /models indisponible"
fi
if ! jq -e --arg model "${MODEL}" '.data[]? | select(.id == $model)' "${models_response}" >/dev/null; then
  show_response_on_error "${models_response}"
  die "le modele ${MODEL} n'est pas accessible avec cette virtual key"
fi
pass "authentification, virtual key et modele"

basic_payload="${TMP_DIR}/basic-payload.json"
basic_response="${TMP_DIR}/basic-response.json"
jq -n --arg model "${MODEL}" '{
  model: $model,
  input: "Reponds exactement CODEX_RESPONSES_OK",
  store: false,
  max_output_tokens: 64
}' >"${basic_payload}"
post_json "${basic_payload}" "${basic_response}" "reponse simple"
basic_text="$(extract_output_text "${basic_response}")"
[[ "${basic_text}" == *CODEX_RESPONSES_OK* ]] || die "reponse simple: marqueur attendu absent"
pass "Responses API sans outil"

tool_path="docker/vllm-secret-entrypoint.sh"
tool_payload="${TMP_DIR}/tool-payload.json"
tool_response="${TMP_DIR}/tool-response.json"
jq -n --arg model "${MODEL}" --arg path "${tool_path}" '{
  model: $model,
  input: ("Lis " + $path + " avec read_file. Ne suppose jamais son contenu."),
  tools: [{
    type: "function",
    name: "read_file",
    description: "Lit le contenu d un fichier du workspace.",
    parameters: {
      type: "object",
      properties: {path: {type: "string"}},
      required: ["path"],
      additionalProperties: false
    }
  }],
  tool_choice: {type: "function", name: "read_file"},
  parallel_tool_calls: true,
  store: false,
  max_output_tokens: 256
}' >"${tool_payload}"
post_json "${tool_payload}" "${tool_response}" "function call"
if ! jq -e --arg path "${tool_path}" '
  .output[]?
  | select(.type == "function_call" and .name == "read_file" and (.call_id | length > 0))
  | (.arguments | fromjson | .path == $path)
' "${tool_response}" >/dev/null; then
  show_response_on_error "${tool_response}"
  die "function call: appel read_file structure absent ou invalide"
fi
pass "function_call structure via /responses"

tool_result_payload="${TMP_DIR}/tool-result-payload.json"
tool_result_response="${TMP_DIR}/tool-result-response.json"
jq -n --slurpfile first "${tool_response}" --arg model "${MODEL}" --arg path "${tool_path}" '
  ($first[0].output[] | select(.type == "function_call" and .name == "read_file")) as $call
  | {
      model: $model,
      instructions: "Le resultat de l outil est fourni. Reponds exactement CODEX_TOOL_LOOP_OK sans appeler d autre outil.",
      input: [
        {role: "user", content: ("Lis " + $path + " puis confirme le resultat.")},
        $call,
        {
          type: "function_call_output",
          call_id: $call.call_id,
          output: "CODEX_FILE_CONTENT_OK: contenu de test retourne par read_file"
        }
      ],
      tools: [{
        type: "function",
        name: "read_file",
        description: "Lit le contenu d un fichier du workspace.",
        parameters: {
          type: "object",
          properties: {path: {type: "string"}},
          required: ["path"],
          additionalProperties: false
        }
      }],
      tool_choice: "auto",
      parallel_tool_calls: true,
      store: false,
      max_output_tokens: 256
    }
' >"${tool_result_payload}"
post_json "${tool_result_payload}" "${tool_result_response}" "retour d outil"
tool_result_text="$(extract_output_text "${tool_result_response}")"
[[ "${tool_result_text}" == *CODEX_TOOL_LOOP_OK* ]] || {
  show_response_on_error "${tool_result_response}"
  die "retour d outil: le modele n'a pas exploite function_call_output"
}
pass "boucle function_call puis function_call_output"

stream_payload="${TMP_DIR}/stream-payload.json"
stream_response="${TMP_DIR}/stream-response.sse"
jq '. + {stream: true}' "${tool_payload}" >"${stream_payload}"
if ! curl "${CURL_COMMON[@]}" \
  --no-buffer \
  -H 'Accept: text/event-stream' \
  -H 'Content-Type: application/json' \
  --data-binary "@${stream_payload}" \
  "${RESPONSES_URL}" \
  -o "${stream_response}"
then
  show_response_on_error "${stream_response}"
  die "streaming SSE: echec HTTP"
fi
grep -Eq '"type"[[:space:]]*:[[:space:]]*"response\.created"' "${stream_response}" || die "streaming SSE: response.created absent"
grep -Eq '"type"[[:space:]]*:[[:space:]]*"response\.function_call_arguments\.done"' "${stream_response}" || die "streaming SSE: arguments de fonction absents"
grep -Eq '"type"[[:space:]]*:[[:space:]]*"response\.completed"' "${stream_response}" || die "streaming SSE: response.completed absent"
grep -Eq '^data:[[:space:]]*\[DONE\][[:space:]]*$' "${stream_response}" || die "streaming SSE: marqueur [DONE] absent"
if grep -Eq '"type"[[:space:]]*:[[:space:]]*"(error|response\.failed)"' "${stream_response}"; then
  show_response_on_error "${stream_response}"
  die "streaming SSE: evenement d erreur recu"
fi
pass "streaming SSE des function calls"

if [[ "${CONTEXT_TEST_TOKENS}" -gt 0 ]]; then
  context_text="${TMP_DIR}/context.txt"
  context_payload="${TMP_DIR}/context-payload.json"
  context_response="${TMP_DIR}/context-response.json"
  awk -v count="${CONTEXT_TEST_TOKENS}" 'BEGIN {
    split("alpha beta gamma delta epsilon zeta eta theta", words, " ")
    for (i = 0; i < count; i++) {
      printf "%s ", words[(i % 8) + 1]
    }
  }' >"${context_text}"
  jq -n --arg model "${MODEL}" --rawfile context "${context_text}" '{
    model: $model,
    instructions: "Ignore le texte de remplissage et reponds exactement CODEX_LONG_CONTEXT_OK.",
    input: ("Debut du contexte.\n" + $context + "\nFin du contexte. Reponds maintenant."),
    store: false,
    max_output_tokens: 64
  }' >"${context_payload}"
  post_json "${context_payload}" "${context_response}" "contexte long"
  context_result="$(extract_output_text "${context_response}")"
  [[ "${context_result}" == *CODEX_LONG_CONTEXT_OK* ]] || {
    show_response_on_error "${context_response}"
    die "contexte long: marqueur attendu absent"
  }
  pass "contexte long (~${CONTEXT_TEST_TOKENS} tokens de remplissage)"
else
  log "SKIP: test de contexte long desactive"
fi

printf '\n[codex-test] COMPATIBLE: %s a reussi %d tests Codex via LiteLLM.\n' "${MODEL}" "${PASS_COUNT}"

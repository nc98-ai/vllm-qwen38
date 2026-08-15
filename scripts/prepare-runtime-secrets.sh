#!/usr/bin/env bash
set -Eeuo pipefail

: "${RUNTIME_DIR:?RUNTIME_DIR is required}"
: "${VLLM_API_KEY:?VLLM_API_KEY is required}"

secrets_dir="${RUNTIME_DIR}/secrets"
staging_dir="$(mktemp -d "${RUNTIME_DIR}/.secrets.XXXXXX")"

cleanup() {
  rm -rf "${staging_dir}"
}
trap cleanup EXIT

mkdir -p "${secrets_dir}"
umask 077

write_secret() {
  local name="$1"
  local plain_value="$2"
  local base64_value="$3"
  local target="${staging_dir}/${name}"

  if [[ -n "${base64_value}" ]]; then
    printf '%s' "${base64_value}" | base64 --decode > "${target}"
  elif [[ -n "${plain_value}" ]]; then
    printf '%s' "${plain_value}" > "${target}"
  else
    echo "Missing required secret: ${name} or ${name}_B64" >&2
    exit 1
  fi

  if [[ ! -s "${target}" ]]; then
    echo "Decoded secret is empty: ${name}" >&2
    exit 1
  fi
}

printf '%s' "${VLLM_API_KEY}" > "${staging_dir}/vllm_api_key.txt"
write_secret "VLLM_SSL_KEY" "${VLLM_SSL_KEY:-}" "${VLLM_SSL_KEY_B64:-}"
write_secret "VLLM_SSL_CERT" "${VLLM_SSL_CERT:-}" "${VLLM_SSL_CERT_B64:-}"
write_secret "VLLM_SSL_FULLCHAIN" "${VLLM_SSL_FULLCHAIN:-}" "${VLLM_SSL_FULLCHAIN_B64:-}"

openssl pkey -in "${staging_dir}/VLLM_SSL_KEY" -noout >/dev/null
openssl x509 -in "${staging_dir}/VLLM_SSL_CERT" -noout -checkend 0 >/dev/null
openssl x509 -in "${staging_dir}/VLLM_SSL_FULLCHAIN" -noout -checkend 0 >/dev/null

key_pubkey="$(openssl pkey -in "${staging_dir}/VLLM_SSL_KEY" -pubout -outform DER 2>/dev/null | openssl sha256)"
cert_pubkey="$(openssl x509 -in "${staging_dir}/VLLM_SSL_CERT" -pubkey -noout | openssl pkey -pubin -outform DER 2>/dev/null | openssl sha256)"
fullchain_pubkey="$(openssl x509 -in "${staging_dir}/VLLM_SSL_FULLCHAIN" -pubkey -noout | openssl pkey -pubin -outform DER 2>/dev/null | openssl sha256)"

if ! [[ "${key_pubkey}" == "${cert_pubkey}" && "${key_pubkey}" == "${fullchain_pubkey}" ]]; then
  echo "TLS private key, certificate and full chain do not match" >&2
  exit 1
fi

install -m 600 "${staging_dir}/vllm_api_key.txt" "${RUNTIME_DIR}/vllm_api_key.txt"
install -m 600 "${staging_dir}/VLLM_SSL_KEY" "${secrets_dir}/VLLM_SSL_KEY"
install -m 600 "${staging_dir}/VLLM_SSL_CERT" "${secrets_dir}/VLLM_SSL_CERT"
install -m 600 "${staging_dir}/VLLM_SSL_FULLCHAIN" "${secrets_dir}/VLLM_SSL_FULLCHAIN"
install -m 700 docker/vllm-secret-entrypoint.sh "${RUNTIME_DIR}/vllm-secret-entrypoint.sh"

printf '[secrets] API key and TLS material validated and installed\n'

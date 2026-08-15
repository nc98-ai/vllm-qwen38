#!/usr/bin/env bash
set -Eeuo pipefail

CERT_DIR="${1:-./secrets}"
COMMON_NAME="${2:-localhost}"
DAYS_VALID="${DAYS_VALID:-825}"

mkdir -p "${CERT_DIR}"

openssl req \
  -x509 \
  -nodes \
  -newkey rsa:4096 \
  -sha256 \
  -days "${DAYS_VALID}" \
  -keyout "${CERT_DIR}/VLLM_SSL_KEY" \
  -out "${CERT_DIR}/VLLM_SSL_CERT" \
  -subj "/C=NC/ST=Noumea/L=Noumea/O=OPT-NC/OU=IA/CN=${COMMON_NAME}" \
  -addext "subjectAltName=DNS:${COMMON_NAME},DNS:localhost,IP:127.0.0.1"

cp "${CERT_DIR}/VLLM_SSL_CERT" "${CERT_DIR}/VLLM_SSL_FULLCHAIN"

chmod 600 "${CERT_DIR}/VLLM_SSL_KEY"
chmod 600 "${CERT_DIR}/VLLM_SSL_CERT" "${CERT_DIR}/VLLM_SSL_FULLCHAIN"

echo "Certificats generes dans ${CERT_DIR}"

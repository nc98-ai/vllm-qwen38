#!/usr/bin/env bash
set -euo pipefail

if [ ! -r "${SGLANG_API_KEY_FILE}" ]; then
    echo "Erreur: impossible de lire ${SGLANG_API_KEY_FILE}" >&2
    exit 1
fi

API_KEY="$(cat "${SGLANG_API_KEY_FILE}")"

exec python3 -m sglang.launch_server \
    --api-key "${API_KEY}" \
    "$@"
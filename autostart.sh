#!/usr/bin/env bash
set -Eeuo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

exec /usr/bin/docker compose \
	--env-file docker/.env \
	-f docker/docker-compose-sglang.yml \
	up --force-recreate --remove-orphans
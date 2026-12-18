#!/usr/bin/env bash
set -Eeuo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"


# bloc pour attendre que le CDI NVIDIA soit prêt
wait_for_nvidia_cdi() {
	local timeout=120
	local elapsed=0
	local cdi_spec=/var/run/cdi/nvidia.yaml

	while (( elapsed < timeout )); do
		if [[ -c /dev/nvidiactl && -r "$cdi_spec" ]] \
			&& /usr/bin/nvidia-smi >/dev/null 2>&1 \
			&& /usr/bin/nvidia-ctk cdi list 2>/dev/null \
				| /usr/bin/grep -qx 'nvidia.com/gpu=all'; then
			return 0
		fi

		/usr/bin/sleep 2
		(( elapsed += 2 ))
	done

	printf 'NVIDIA CDI is not ready after %ss (expected %s and nvidia.com/gpu=all)\n' \
		"$timeout" "$cdi_spec" >&2
	return 1
}

wait_for_nvidia_cdi

# démarrage du conteneur après attente du CDI NVIDIA
exec /usr/bin/docker compose \
	--env-file docker/.env \
	-f docker/docker-compose-sglang.yml \
	up --force-recreate --remove-orphans

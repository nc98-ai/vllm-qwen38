# Documentation Developpement

## Vue d'ensemble technique

Le projet repose sur un service Docker principal :

- `vllm` pour l'inference, l'exposition HTTPS et le controle d'acces

Le deploiement cible est automatise via deux workflows CD :

- `.github/workflows/deploy-self-hosted.yml` pour `podman compose`
- `.github/workflows/deploy-self-hosted.quadlet.yml` pour les `quadlets` sur Rocky Linux 9

## Fichiers importants

### Orchestration

- `docker/docker-compose-vllm.yml`
- `.github/workflows/deploy-self-hosted.yml`
- `.github/workflows/deploy-self-hosted.quadlet.yml`
- `docker/quadlets/vllm-qwen38.network.template`
- `docker/quadlets/vllm-qwen38.container.template`

### Documentation

- `README.md`
- `docs/FONCTIONNEL.md`
- `docs/SECURITE.md`

## Fonctionnement des workflows CD utilisant les runners GitHub

### Workflow compose (`deploy-self-hosted.yml`)

Le workflow self-hosted utilise `docker/podman compose`. Il fait les operations suivantes :

1. resolution du nom d'environnement de deploiement
2. validation de `ENV_NAME`
3. validation de `MODEL_NAME`
4. validation de `MODEL_REVISION`
5. validation de `TENSOR_PARALLEL_SIZE`
6. validation de `MAX_MODEL_LEN`
7. validation de `GPU_MEMORY_UTILIZATION`
8. validation de `VLLM_HTTPS_HOST_PORT`
9. validation de `VLLM_BIND_ADDRESS`
10. validation de `HF_CACHE_VOLUME_NAME`
11. creation des repertoires persistants de runtime
12. preparation des secrets
13. generation d'un fichier d'override `docker-compose`
14. arret d'une eventuelle unite Quadlet concurrente
15. suppression ciblee des conteneurs du stack courant
16. redeploiement avec `docker compose`

### Workflow quadlet (`deploy-self-hosted.quadlet.yml`)

Le workflow self-hosted `quadlet` fait les operations suivantes :

1. resolution du nom d'environnement de deploiement
2. validation de `ENV_NAME`
3. validation de `MODEL_NAME`
4. validation de `MODEL_REVISION`
5. validation de `TENSOR_PARALLEL_SIZE`
6. validation de `MAX_MODEL_LEN`
7. validation de `GPU_MEMORY_UTILIZATION`
8. validation de `VLLM_HTTPS_HOST_PORT`
9. validation de `VLLM_BIND_ADDRESS`
10. validation de `HF_CACHE_VOLUME_NAME`
11. creation des repertoires persistants de runtime
12. preparation des secrets
13. arret des anciennes unites et suppression d'un eventuel conteneur Compose
14. generation des fichiers quadlet depuis les templates dans `docker/quadlets`
15. `systemctl --user daemon-reload`
16. redemarrage du service `vllm-qwen38-<ENV_NAME>.service`
17. verification post-deploiement via appel HTTPS local

Important :
les variables `vars.*` et secrets `secrets.*` utilises par `deploy-self-hosted.quadlet.yml`
proviennent de l'environnement GitHub selectionne au lancement du workflow.

## CI de qualification

La CI infra est definie dans `.github/workflows/ci-infra-sanity.yml`.
Elle peut aussi etre executee localement via `bash scripts/ci-infra-sanity-local.sh`.
Le workflow `ci-infra-sanity.yml` appelle directement ce meme script pour eviter
toute divergence entre les controles locaux et GitHub Actions.

### Ce que la CI verifie

1. validite des scripts shell via `shellcheck`
2. validite YAML sur `.github/workflows` et `docker/docker-compose-vllm.yml`
3. validation des variables de deploiement
4. resolution correcte du fichier compose via `compose config -q`
5. generation locale de fixtures TLS minimales pour les tests
6. rendu du template Quadlet
7. coherence des options entre Compose, Quadlet et workflows

## Variables GitHub attendues

### Variables d'environnement GitHub

- `ENV_NAME`
- `MODEL_NAME`
- `MODEL_REVISION`
- `TENSOR_PARALLEL_SIZE`
- `MAX_MODEL_LEN`
- `GPU_MEMORY_UTILIZATION`
- `VLLM_BIND_ADDRESS`
- `VLLM_HTTPS_HOST_PORT`
- `HF_CACHE_VOLUME_NAME` (optionnelle, valeur par defaut `vllm-qwen38-huggingface-cache`)

### Secrets GitHub

- `VLLM_API_KEY`
- `VLLM_SSL_KEY` ou `VLLM_SSL_KEY_B64`
- `VLLM_SSL_CERT` ou `VLLM_SSL_CERT_B64`
- `VLLM_SSL_FULLCHAIN` ou `VLLM_SSL_FULLCHAIN_B64`

## Parametres applicatifs importants

### Modele

Le modele actif est defini dans `docker/docker-compose-vllm.yml`.

Le modele de reference du projet est `Qwen/Qwen3.8-27B-FP8`.
Pour ce modele, `TENSOR_PARALLEL_SIZE` doit etre ajuste au nombre de GPU effectivement alloues a `vllm`.
L'image conteneur de reference actuellement validee pour le mode compose local est `vllm/vllm-openai:qwen38-x86_64-cu130`.
Le mode quadlet reste epingle sur `docker.io/vllm/vllm-openai:qwen38-x86_64-cu130@sha256:d392f621bb3e372ecc09f0b0cb88099afe9fa05d37a0450de45eeb8c12b6787e`.

### Cache HF persistant

Le cache Hugging Face depend du mode de lancement :

- en compose local, il utilise le volume nomme `${HF_CACHE_VOLUME_NAME:-vllm-qwen38-huggingface-cache}`
- via les workflows et quadlets, il reutilise ce meme volume nomme Podman

## Points d'attention en developpement

### Healthcheck

- `vllm` est considere pret quand `/v1/models` repond
- `vllm` devient joignable en HTTPS lorsque ce signal est disponible

### HTTPS only

Le stack n'expose plus de port HTTP.

Le port public a publier est :

- `VLLM_HTTPS_HOST_PORT`

Le conteneur `vllm` ecoute en interne sur le port `443`.

### Multi-GPU pour Qwen3.8-27B-FP8

- `TENSOR_PARALLEL_SIZE` pilote `--tensor-parallel-size` au demarrage de `vllm`
- le projet active aussi `ipc: host` / `--ipc=host` pour fiabiliser la memoire partagee PyTorch
- verifier que le nombre de GPU visibles correspond a `TENSOR_PARALLEL_SIZE`

### Certificat autosigne pour le developpement

```bash
./docker/certs/generate-selfsigned-cert.sh
```

Le script genere `VLLM_SSL_KEY`, `VLLM_SSL_CERT` et `VLLM_SSL_FULLCHAIN` dans `./secrets`.
Renseigner ensuite les variables correspondantes dans l'environnement GitHub.

## Verification rapide

### Verifier le conteneur vllm

```bash
docker ps --filter name=vllm_qwen38-<ENV_NAME>
journalctl --user -u vllm-qwen38-<ENV_NAME>.service -f
```

### Tester l'inference

```bash
port=4446
MODEL_NAME=Qwen/Qwen3.8-27B-FP8
curl -k "https://127.0.0.1:$port/v1/completions" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $(cat secrets/vllm_api_key.txt)" \
  -d "{
    \"model\": \"${MODEL_NAME}\",
    \"prompt\": \"Qui est Napoleon ?\",
    \"temperature\": 0.2,
    \"max_tokens\": 80
  }"
```

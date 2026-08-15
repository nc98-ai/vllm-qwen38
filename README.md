## Documentation

- `docs/FONCTIONNEL.md`
- `docs/DEVELOPPEMENT.md`
- `docs/SECURITE.md`


## CI locale sans impact service

Pour lancer les controles CI en local:

```bash
bash scripts/ci-infra-sanity-local.sh
```

Le script nettoie par defaut les anciennes images de test CI locale.
Pour conserver ces images:

```bash
bash scripts/ci-infra-sanity-local.sh --no-cleanup-images
```

Details complets des verifications CI dans `docs/DEVELOPPEMENT.md`.


### Variables GitHub attendues

- `ENV_NAME`
- `MODEL_NAME`
- `MODEL_REVISION`
- `TENSOR_PARALLEL_SIZE`
- `MAX_MODEL_LEN`
- `GPU_MEMORY_UTILIZATION`
- `VLLM_HTTPS_HOST_PORT`

### Secrets GitHub attendus

- `VLLM_API_KEY`
- `VLLM_SSL_KEY` ou `VLLM_SSL_KEY_B64`
- `VLLM_SSL_CERT` ou `VLLM_SSL_CERT_B64`
- `VLLM_SSL_FULLCHAIN` ou `VLLM_SSL_FULLCHAIN_B64`

### Comportement de demarrage

- `vllm` est considere pret quand `GET /v1/models` repond en HTTPS
- `vllm` expose directement l'API en HTTPS
- l'acces externe est uniquement en HTTPS
- toutes les requetes API doivent fournir `Authorization: Bearer $VLLM_API_KEY`
- le modele cible `Qwen/Qwen3.8-27B-FP8` suppose un deploiement multi-GPU pilote via `TENSOR_PARALLEL_SIZE`
- `MODEL_REVISION` permet d'epingler une revision Hugging Face precise du modele
- l'image conteneur de reference est `docker.io/vllm/vllm-openai:qwen38-x86_64-cu130`

### Deploiement DEV sur un hote

```bash
curl -s -o /dev/null -w "dispatch HTTP %{http_code}\n" -X POST \
  -H "Accept: application/vnd.github+json" \
  -H "Authorization: Bearer $GITHUB_TOKEN" \
  https://api.github.com/repos/nc98-ai/vllm-qwen38/actions/workflows/deploy-self-hosted.yml/dispatches \
  -d '{"ref":"main","inputs":{"target_env":"ENV_QUL-OPTNC"}}'
```


## Verifications fonctionnelles

### Verifier les modeles exposes par vllm

```bash
PORT=4446
curl -k https://127.0.0.1:$PORT/v1/models \
  -H "Authorization: Bearer $(cat docker/vllm_api_key.txt)"
```

### Verifier une completion

```bash
PORT=4446
curl -k https://127.0.0.1:$PORT/v1/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $(cat docker/vllm_api_key.txt)" \
  -d '{
    "model": "Qwen/Qwen3.8-27B-FP8",
    "prompt": "Qui est Napoleon ?",
    "temperature": 0.2,
    "max_tokens": 80
  }'
```

### Verifier une inference conversationnelle

```bash
PORT=4446
curl -k https://127.0.0.1:$PORT/v1/chat/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $(cat docker/vllm_api_key.txt)" \
  -d '{
    "model": "Qwen/Qwen3.8-27B-FP8",
    "messages": [
      { "role": "user", "content": "Donne-moi un resume en 3 phrases de la Nouvelle-Caledonie." }
    ],
    "temperature": 0.2,
    "max_tokens": 200
  }'
```

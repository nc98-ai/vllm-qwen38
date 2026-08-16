## Documentation

- `docs/FONCTIONNEL.md`
- `docs/DEVELOPPEMENT.md`
- `docs/SECURITE.md`


## CI locale sans impact service

Pour lancer les controles CI en local:

```bash
bash scripts/ci-infra-sanity-local.sh
```

Details complets des verifications CI dans `docs/DEVELOPPEMENT.md`.


### Variables GitHub attendues

- `ENV_NAME`
- `MODEL_NAME`
- `MODEL_REVISION`
- `TENSOR_PARALLEL_SIZE`
- `MAX_MODEL_LEN`
- `GPU_MEMORY_UTILIZATION`
- `VLLM_BIND_ADDRESS`
- `VLLM_HTTPS_HOST_PORT`
- `HF_CACHE_VOLUME_NAME`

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
- l'image conteneur de reference actuellement validee est `vllm/vllm-openai:qwen38-x86_64-cu130`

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
  -H "Authorization: Bearer $(cat secrets/vllm_api_key.txt)"
```

### Verifier une completion

```bash
PORT=4446
curl -k https://127.0.0.1:$PORT/v1/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $(cat secrets/vllm_api_key.txt)" \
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
  -H "Authorization: Bearer $(cat secrets/vllm_api_key.txt)" \
  -d '{
    "model": "Qwen/Qwen3.8-27B-FP8",
    "messages": [
      { "role": "user", "content": "Donne-moi un resume en 3 phrases de la Nouvelle-Caledonie." }
    ],
    "temperature": 0.2,
    "max_tokens": 200
  }'
```

### Secret local pour un lancement manuel

Pour un lancement local hors workflow GitHub, placer la cle API ici :

```bash
printf '%s' 'ton-api-key' > secrets/vllm_api_key.txt
chmod 600 secrets/vllm_api_key.txt
```

### tests avec litellm
Ces tests necessitent en prerequis la configuration dans liteLLM du modele déployé (étape non décrite ici)

```bash
#lister les modeles autorisés
litellmdomain=llmgw-qul.intranet.opt
curl "https://$litellmdomain/v1/models"   -H "Authorization: Bearer <secretkey>"

# inférence en /v1/chat/completions
curl -X POST "https://<URL_LITELLM>/v1/chat/completions" \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <VIRTUAL_KEY>" \
-d '{
  "model": "<nom_modele_dans_litellm>",
  "messages": [
    {
      "role": "user",
      "content": "Donne-moi un resume en 1 phrase courte de la Nouvelle-Caledonie."
    }
  ],
  "temperature": 0.2,
  "max_tokens": 200
}'

# inférence en /v1/responses
litellmdomain=llmgw-qul.intranet.opt

curl https://$litellmdomain/v1/responses   -H "Authorization: Bearer $(cat secrets/litellm_vk.txt)"   -H "Content-Type: application/json"   -d '{
  "model": "Qwen/Qwen3.8-27B-FP8",
  "input": "qui est napoleon."
}'

# inférence avec tools/functions sur /v1/chat/completion
litellmdomain=llmgw-qul.intranet.opt
curl --fail-with-body "https://${litellmdomain}/v1/chat/completions" -H "Authorization: Bearer $(<secrets/litellm_vk.txt)" -H "Content-Type: application/json" --data-raw '{"model":"Qwen/Qwen3.8-27B-FP8","messages":[{"role":"system","content":"Tu es un agent de développement. Utilise les outils disponibles pour examiner les fichiers avant de répondre."},{"role":"user","content":"Lis le fichier docker/vllm-secret-entrypoint.sh puis explique son contenu. Ne suppose pas son contenu."}],"tools":[{"type":"function","function":{"name":"read_file","description":"Lit le contenu d’un fichier présent dans le workspace.","parameters":{"type":"object","properties":{"path":{"type":"string","description":"Chemin absolu du fichier à lire."}},"required":["path"],"additionalProperties":false}}}],"tool_choice":{"type":"function","function":{"name":"read_file"}},"temperature":0,"max_tokens":500}'
```
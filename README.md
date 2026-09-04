## Documentation

- `docs/FONCTIONNEL.md`
- `docs/DEVELOPPEMENT.md`
- `docs/SECURITE.md`


## CI locale sans impact service

Pour lancer les controles CI en local:

```bash
bash scripts/ci-infra-sanity-local.sh
```

Cette suite est non destructive : elle ne redemarre aucun service. Elle execute
ShellCheck, yamllint, les controles de coherence, le rendu Compose, la generation
des fixtures TLS, la preparation des secrets et le rendu Quadlet. Sur un hote
Podman, le generateur Quadlet natif est egalement execute en mode `--dryrun`.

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
- `HF_CACHE_VOLUME_NAME` (optionnelle, defaut : `vllm-qwen38-huggingface-cache`)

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
- le modele cible `Qwen/Qwen3.8-27B-FP8` utilise actuellement un GPU avec `TENSOR_PARALLEL_SIZE=1`
- la longueur de contexte actuellement configuree est `MAX_MODEL_LEN=131072`
- les function tools sont actives avec `qwen3_xml` en Compose comme en Quadlet
- `MODEL_REVISION` permet d'epingler une revision Hugging Face precise du modele
- l'image conteneur de reference actuellement validee est `vllm/vllm-openai:qwen38-x86_64-cu130`

### Stockage du modele

Compose et Quadlet reutilisent le meme volume Podman nomme, par defaut
`vllm-qwen38-huggingface-cache`. Sur l'hote actuellement valide, son contenu est
stocke sous `/data1/podman/volumes/vllm-qwen38-huggingface-cache/_data`.

Pour verifier l'emplacement effectif sans modifier le volume :

```bash
podman volume inspect vllm-qwen38-huggingface-cache \
  --format '{{.Mountpoint}}'
```

### Deploiement Compose sur un hote

```bash
curl -s -o /dev/null -w "dispatch HTTP %{http_code}\n" -X POST \
  -H "Accept: application/vnd.github+json" \
  -H "Authorization: Bearer $GITHUB_TOKEN" \
  https://api.github.com/repos/nc98-ai/vllm-qwen38/actions/workflows/deploy-self-hosted.yml/dispatches \
  -d '{"ref":"main","inputs":{"target_env":"ENV_QUL-OPTNC"}}'
```

### Deploiement Quadlet sur un hote

```bash
curl -s -o /dev/null -w "dispatch HTTP %{http_code}\n" -X POST \
  -H "Accept: application/vnd.github+json" \
  -H "Authorization: Bearer $GITHUB_TOKEN" \
  https://api.github.com/repos/nc98-ai/vllm-qwen38/actions/workflows/deploy-self-hosted.quadlet.yml/dispatches \
  -d '{"ref":"main","inputs":{"target_env":"ENV_QUL-OPTNC"}}'
```

Les deux workflows partagent un verrou par environnement. Lors d'un changement
de mode, le workflow arrete l'ancien gestionnaire avant de recreer le service,
ce qui evite les conflits de conteneur et de port.

### Demarrage local de SGLang

```bash
docker compose -f docker/docker-compose-sglang.yml up -d --force-recreate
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

### Verifier l'API Responses de SGLang

```bash
PORT=4446
curl --fail-with-body -k https://127.0.0.1:$PORT/v1/responses \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $(cat secrets/vllm_api_key.txt)" \
  -d '{
    "model": "Qwen/Qwen3.8-27B-FP8",
    "input": "Reponds simplement : OK",
    "max_output_tokens": 10
  }'

# test image
PORT=4446
curl --fail-with-body -k https://127.0.0.1:4446/v1/chat/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $(cat secrets/vllm_api_key.txt)" \
  -d "{
    \"model\": \"Qwen/Qwen3.8-27B-FP8\",
    \"messages\": [{
      \"role\": \"user\",
      \"content\": [
        {\"type\": \"text\", \"text\": \"Que vois-tu dans cette image ?\"},
        {\"type\": \"image_url\", \"image_url\": {
          \"url\": \"data:image/png;base64,$(base64 -w0 image.png)\"
        }}
      ]
    }],
    \"max_tokens\": 100
  }"  
```

### Secret local pour un lancement manuel

Pour un lancement local hors workflow GitHub, placer la cle API ici :

```bash
printf '%s' 'ton-api-key' > secrets/vllm_api_key.txt
chmod 600 secrets/vllm_api_key.txt
```

### Tests avec LiteLLM et Codex

Ces tests supposent que le modele est configure dans LiteLLM et que la virtual
key `secrets/litellm_vk.txt` est autorisee a l'utiliser.

Le test automatise de compatibilite avec le protocole utilise par Codex valide
le refus d'une requete sans cle, l'authentification avec la virtual key,
`/v1/responses`, les function tools, la boucle de retour d'outil, le streaming
SSE et un contexte d'environ 16K tokens :

```bash
litellmdomain=llmgw-qul.intranet.opt
bash scripts/test-codex-vibecoding.sh "https://${litellmdomain}/v1"
```

Pour un test de contexte plus exigeant, mais conservant une marge sous la limite
de 131072 tokens :

```bash
CODEX_CONTEXT_TEST_TOKENS=65536 \
  bash scripts/test-codex-vibecoding.sh "https://${litellmdomain}/v1"
```

Le controle du refus sans authentification peut uniquement etre desactive pour
un proxy volontairement public avec `CODEX_EXPECT_AUTH_REQUIRED=0`.

### Tests LiteLLM manuels

```bash
# lister les modeles autorises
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

# inference avec tools/functions sur /v1/chat/completions
litellmdomain=llmgw-qul.intranet.opt
curl --fail-with-body "https://${litellmdomain}/v1/chat/completions" -H "Authorization: Bearer $(<secrets/litellm_vk.txt)" -H "Content-Type: application/json" --data-raw '{"model":"Qwen/Qwen3.8-27B-FP8","messages":[{"role":"system","content":"Tu es un agent de développement. Utilise les outils disponibles pour examiner les fichiers avant de répondre."},{"role":"user","content":"Lis le fichier docker/vllm-secret-entrypoint.sh puis explique son contenu. Ne suppose pas son contenu."}],"tools":[{"type":"function","function":{"name":"read_file","description":"Lit le contenu d’un fichier présent dans le workspace.","parameters":{"type":"object","properties":{"path":{"type":"string","description":"Chemin absolu du fichier à lire."}},"required":["path"],"additionalProperties":false}}}],"tool_choice":{"type":"function","function":{"name":"read_file"}},"temperature":0,"max_tokens":500}'
```

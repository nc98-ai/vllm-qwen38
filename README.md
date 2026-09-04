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

### Demarrage automatique de SGLang avec systemd utilisateur

Le script `autostart.sh` lance Compose au premier plan afin que systemd
supervise directement le conteneur. Installer le script et l'unite systemd :

```bash
mkdir -p ~/.config/systemd/user
chmod +x autostart.sh
cp sglang-qwen38.service ~/.config/systemd/user/
loginctl enable-linger "$USER"
systemctl --user daemon-reload
systemctl --user enable sglang-qwen38.service
systemctl --user start sglang-qwen38.service
```

Verifier l'etat du service et suivre ses logs :

```bash
systemctl --user status sglang-qwen38.service
journalctl --user -u sglang-qwen38.service -f
```

Pour redemarrer ou arreter le service :

```bash
systemctl --user restart sglang-qwen38.service
systemctl --user stop sglang-qwen38.service
```

### Benchmarks

Contexte du benchmark realise le 4 septembre 2026 :

- GPU : NVIDIA A100-SXM4-80GB, 81920 MiB, pilote NVIDIA 595.71.05
- RAM systeme : 166 GiB, sans swap
- Image : `docker.io/lmsysorg/sglang:qwen38-27b`
- SGLang : `0.0.0.dev0+qwen38.27b.g561c8f3`
- Modele : `Qwen/Qwen3.8-27B-FP8`, revision `017b9c7af6b5689d5dd426a76e0bc077eb5ca20a`
- Parallelisme tensoriel : `--tp-size 1`
- Contexte maximal : `--context-length 65536`
- Cache KV GPU : FP8 `e4m3`, 208927 tokens, environ 6,38 Go
- HiCache : active avec `--enable-hierarchical-cache`, `--hicache-size 64` et
  `--hicache-write-policy write_through`
- HiCache RAM observee : 34,10 Go pour le KV host pool et 30,02 Go pour le
  cache Mamba hierarchique
- Memoire statique GPU : `--mem-fraction-static 0.9`
- Requetes simultanees configurees : `--max-running-requests 64`, limitees en
  pratique a 7 par le cache Mamba
- Backend attention : `flashinfer`, prefilling par blocs de 2048 tokens

Les outils utilises sont `curl`, `jq`, `nvidia-smi`, Podman et le benchmark
officiel SGLang `python3 -m sglang.benchmark.serving`. Les tests curl utilisent
le certificat autosigne avec `-k` et la cle API locale.

Mesures curl reussies sur `/v1/chat/completions`, avec 19 tokens en entree et 2
tokens en sortie :

- 5 requetes sequentielles : 125,6 a 132,1 ms par requete
- 4 requetes simultanees : 351,9 a 353,7 ms par requete, 369 ms au total
- Les 9 requetes ont repondu en HTTP 200 avec le contenu `OK`

Commande du test sequentiel :

```bash
payload='{"model":"Qwen/Qwen3.8-27B-FP8","messages":[{"role":"user","content":"Reponds uniquement par OK."}],"temperature":0,"max_tokens":32}'
key="$(cat secrets/vllm_api_key.txt)"
for i in 1 2 3 4 5; do
  curl --fail-with-body -k -sS \
    -o /tmp/sglang-bench-$i.json \
    -w "run=$i total=%{time_total}s ttfb=%{time_starttransfer}s http=%{http_code}\\n" \
    https://127.0.0.1:4446/v1/chat/completions \
    -H "Content-Type: application/json" \
    -H "Authorization: Bearer $key" \
    -d "$payload"
  jq '{prompt_tokens:.usage.prompt_tokens, completion_tokens:.usage.completion_tokens, total_tokens:.usage.total_tokens}' \
    /tmp/sglang-bench-$i.json
done
```

Commande du test officiel SGLang (16 requetes, 512 tokens en entree, 128 en
sortie, concurrence 7, 2 requetes de chauffe) :

Cette commande est a executer dans le conteneur `sglang_qwen38-qul` :

```bash
python3 -m sglang.benchmark.serving \
  --backend sglang-oai-chat \
  --base-url https://127.0.0.1:443 \
  --dataset-name random \
  --model Qwen/Qwen3.8-27B-FP8 \
  --tokenizer Qwen/Qwen3.8-27B-FP8 \
  --random-input-len 512 \
  --random-output-len 128 \
  --num-prompts 16 \
  --max-concurrency 7 \
  --warmup-requests 2 \
  --header "Authorization=Bearer $(cat /run/secrets/vllm_api_key)"
```

Ce benchmark officiel n'a pas produit de debit exploitable dans cette
configuration, car son client refuse le certificat autosigne HTTPS pendant le
controle de disponibilite. Les valeurs de debit ci-dessus sont donc les
mesures curl reussies ; elles ne constituent pas un debit soutenu sur une
generation longue.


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

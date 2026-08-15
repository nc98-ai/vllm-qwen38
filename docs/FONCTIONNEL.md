# Documentation Fonctionnelle

## Objectif

Ce projet expose un modele `vLLM` directement en HTTPS.

L'objectif fonctionnel est de fournir :

- une API compatible OpenAI pour interroger un LLM
- une exposition HTTPS directe via `vllm`
- un deploiement automatise par GitHub Actions sur un runner self-hosted
- une separation des environnements `dev`, `qul` et `prd`

## Composants fonctionnels

### 1. vLLM

Le service `vllm` charge le modele et expose l'API en HTTPS.

Fonctions principales :

- chargement du modele Hugging Face configure dans le `docker-compose`
- utilisation d'une image `vllm` specialisee Qwen 3.8
- exposition des routes API `v1/models`, `v1/completions`, `v1/chat/completions`
- terminaison TLS
- controle d'acces par cle API `Bearer`
- gestion du cache local pour eviter les retelechargements complets du modele

### 2. GitHub Actions

Les workflows de deploiement permettent de lancer un redeploiement manuel vers un environnement cible.

Fonctions principales :

- selection de l'environnement GitHub
- chargement des `vars` et `secrets` depuis l'environnement GitHub selectionne
- preparation des secrets runtime
- generation d'un contexte de runtime persistant sur la machine cible
- redeploiement par `docker compose` ou `quadlet`

## Parcours fonctionnel

### Deploiement

1. Un utilisateur declenche le workflow GitHub Actions.
2. Le runner self-hosted recupere le code.
3. Les secrets et variables d'environnement sont resolves depuis l'environnement GitHub cible.
4. `vllm` est demarre avec le modele configure.
5. Le parallelisme tensoriel est applique selon `TENSOR_PARALLEL_SIZE`.
6. `vllm` charge le modele et ouvre son endpoint HTTPS.
7. L'API est accessible via HTTPS.

### Appel API

1. Le client appelle `https://<hote>:<port>/v1/models` ou `https://<hote>:<port>/v1/completions`.
2. `vllm` verifie la presence du header `Authorization: Bearer ...`.
3. Si la cle est valide, `vllm` repond au format OpenAI-compatible.

## Environnements

Chaque environnement GitHub doit definir :

- `ENV_NAME`
- `MODEL_NAME`
- `TENSOR_PARALLEL_SIZE`
- `MAX_MODEL_LEN`
- `GPU_MEMORY_UTILIZATION`
- `VLLM_HTTPS_HOST_PORT`

Chaque environnement GitHub doit aussi fournir les secrets necessaires :

- `VLLM_API_KEY`
- `VLLM_SSL_KEY` ou `VLLM_SSL_KEY_B64`
- `VLLM_SSL_CERT` ou `VLLM_SSL_CERT_B64`
- `VLLM_SSL_FULLCHAIN` ou `VLLM_SSL_FULLCHAIN_B64`

## Repertoire persistant

Le deploiement cree un repertoire persistant sur la machine cible :

`~/SELFHOSTEDRUNNERS/<nom_depot>-<ENV_NAME>`

Ce repertoire contient :

- le cache Hugging Face
- les secrets runtime generes pour le deploiement
- le fichier d'override `docker-compose`

## Comportement de readiness

La disponibilite du service suit la logique suivante :

- `vllm` doit repondre sur `GET /v1/models`
- `vllm` devient joignable en HTTPS des que ce signal est disponible

## Verifications fonctionnelles

### Verifier les modeles exposes

```bash
curl -k https://127.0.0.1:443/v1/models \
  -H "Authorization: Bearer $VLLM_API_KEY"
```

### Verifier une completion

```bash
curl -k https://127.0.0.1:443/v1/completions \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $VLLM_API_KEY" \
  -d '{
    "model": "Qwen/Qwen3.8-27B-FP8",
    "prompt": "Qui est Napoleon ?",
    "temperature": 0.2,
    "max_tokens": 80
  }'
```

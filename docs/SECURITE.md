# Documentation Securite

## Objectif

Ce document recense les principaux mecanismes de protection du projet et les bonnes pratiques associees.

## Mesures de securite en place

### 1. Exposition HTTPS

Le service `vllm` expose l'API en HTTPS uniquement.

Mesures appliquees :

- activation TLS
- exposition publique limitee au port HTTPS configure

### 2. Controle d'acces par cle API

L'acces a l'API exposee par `vllm` est protege par un header :

`Authorization: Bearer <cle>`

La cle attendue provient du secret `VLLM_API_KEY`, monte dans `vllm` au runtime.

Sans cette cle, `vllm` doit repondre `401 Unauthorized`.

### 3. Secrets non commites

Le projet s'appuie sur les secrets GitHub Actions et evite de commiter les secrets runtime.

Secrets attendus :

- `VLLM_API_KEY`
- `VLLM_SSL_KEY` ou `VLLM_SSL_KEY_B64`
- `VLLM_SSL_CERT` ou `VLLM_SSL_CERT_B64`
- `VLLM_SSL_FULLCHAIN` ou `VLLM_SSL_FULLCHAIN_B64`

Variables critiques de configuration :

- `MODEL_NAME`
- `TENSOR_PARALLEL_SIZE`
- `MAX_MODEL_LEN`
- `GPU_MEMORY_UTILIZATION`

### 4. Stockage runtime hors du depot

Les fichiers de runtime sont deposes hors du checkout GitHub Actions dans :

`~/SELFHOSTEDRUNNERS/<nom_depot>-<ENV_NAME>`

Interets :

- eviter les erreurs de permission dans le workspace Git
- limiter le risque d'exposition accidentelle des fichiers runtime
- mieux isoler les donnees persistantes du code source

### 5. Readiness

Le backend `vllm` doit repondre sur `/v1/models` avant d'etre considere pret.

Objectif :

- eviter d'exposer un service pret alors que le backend n'est pas encore exploitable

## Risques residuels

### 1. Certificats autosignes

Les certificats autosignes sont pratiques en environnement de test, mais ils ne constituent pas une solution adequate pour une exposition publique.

Recommandation :

- utiliser un certificat emis par une autorite de confiance en production

### 2. Secrets presents en memoire et sur disque

Les secrets sont ecrits dans des fichiers runtime pour etre montes dans les conteneurs.

Recommandations :

- proteger strictement le compte systeme du runner
- limiter les droits sur `~/SELFHOSTEDRUNNERS`
- purger les anciens environnements inutilises

### 3. Host self-hosted unique

Le runner et les conteneurs tournent sur la meme machine.

Risques :

- concentration des responsabilites
- exposition plus forte si la machine est compromise

Recommandations :

- reserver la machine a ce type de deploiement
- appliquer les mises a jour systeme et Docker
- restreindre les acces SSH

### 4. Journalisation

Les logs applicatifs peuvent contenir des informations sensibles si les prompts ou les erreurs remontent certaines donnees.

Recommandations :

- verifier regulierement les logs
- ne pas journaliser de secrets applicatifs
- limiter l'acces aux sorties Docker et GitHub Actions

## Bonnes pratiques operationnelles

### Rotation des secrets

- changer regulierement `VLLM_API_KEY`
- renouveler les certificats TLS avant expiration
- revoquer toute cle soupconnee compromise

### Verification apres deploiement

Verifier systematiquement :

- que `/v1/models` repond uniquement avec une cle API valide
- que l'appel sans header `Authorization` renvoie `401`
- que le healthcheck interne utilise bien la cle API montee en secret
- que `vllm` est `healthy` ou `up` selon le comportement attendu

### Tests rapides

#### Appel refuse sans cle

```bash
curl -k https://127.0.0.1:443/v1/models
```

#### Appel autorise avec cle

```bash
curl -k https://127.0.0.1:443/v1/models \
  -H "Authorization: Bearer $VLLM_API_KEY"
```

## Recommandations futures

- remplacer les certificats autosignes en production
- ajouter une politique explicite de rotation des secrets
- isoler le runner self-hosted dans un environnement dedie
- ajouter une supervision centralisee des acces et des erreurs

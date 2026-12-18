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

Contexte technique des evaluations realisees du 4 au 6 septembre 2026 :

#### Modele et logiciel

- modele : `Qwen/Qwen3.8-27B-FP8`, modele dense de 27 milliards de parametres ;
- quantification des poids : FP8, telle qu'indiquee par la variante publiee
  `Qwen3.8-27B-FP8` ;
- revision Hugging Face :
  `017b9c7af6b5689d5dd426a76e0bc077eb5ca20a` ;
- image : `docker.io/lmsysorg/sglang:qwen38-27b` ;
- version SGLang : `0.0.0.dev0+qwen38.27b.g561c8f3`.

#### Parametrage d'inference SGLang

- parallelisme tensoriel : `--tp-size 1`, le modele s'execute donc sur une
  seule carte GPU ;
- contexte maximal : `--context-length 65536` tokens ;
- backend d'attention : `--attention-backend flashinfer` ;
- prefill decoupe en blocs de 2048 tokens avec
  `--chunked-prefill-size 2048` ;
- cache KV GPU quantifie en FP8 E4M3 avec
  `--kv-cache-dtype fp8_e4m3` : capacite observee de 208927 tokens pour
  environ 6,38 Go ;
- fraction statique de memoire GPU : `--mem-fraction-static 0.9` ;
- Radix Cache active par defaut ;
- HiCache GPU vers RAM active avec `--enable-hierarchical-cache`,
  `--hicache-size 64` et `--hicache-write-policy write_through` ;
- consommation HiCache observee : 34,10 Go pour le KV host pool et 30,02 Go
  pour le cache Mamba hierarchique ;
- lors de la campagne de debit initiale, `--max-running-requests 64` etait
  configure, mais le cache Mamba limitait la concurrence utile a 7. A la suite
  des mesures, la configuration de production a ete ramenee a
  `--max-running-requests 7` ;
- analyse/reflexion Qwen desactivee avec
  `--default-chat-template-kwargs '{"enable_thinking": false}'` ;
- parseur de raisonnement disponible : `--reasoning-parser qwen3`, sans
  activation du mode de reflexion pour ces benchmarks ;
- parseur d'appels d'outils : `--tool-call-parser qwen3_coder` ;
- mode agentique desactive : les benchmarks mesurent un appel d'inference
  unique par requete, sans boucle d'appels au modele, sans execution d'outil et
  sans reinjection d'un resultat d'outil. La disponibilite du parseur
  `qwen3_coder` n'active pas a elle seule un comportement agentique.

Ces valeurs decrivent les campagnes historiques du 4 au 6 septembre 2026. La
configuration courante active desormais la reflexion et sa conservation entre
les tours avec :

```bash
--default-chat-template-kwargs \
  '{"enable_thinking": true, "preserve_thinking": true}'
```

#### Materiel

- GPU : une NVIDIA A100-SXM4-80GB avec 81920 MiB de VRAM ;
- pilote NVIDIA : `595.71.05` ;
- CPU : Intel Xeon x86_64 a 2,20 GHz, 6 coeurs physiques et 12 threads
  exposes a la machine virtuelle KVM ;
- cache CPU : 192 Kio de L1 donnees, 192 Kio de L1 instructions, 6 Mio de L2
  et 38,5 Mio de L3 ;
- RAM systeme : 166 Gio, sans swap ;
- topologie NUMA : un noeud NUMA.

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

### Benchmark officiel SGLang depuis le conteneur QUL

Le benchmark officiel mesure notamment le debit des requetes, les debits de
tokens en entree et en sortie, la latence de bout en bout, le TTFT, le TPOT et
l'ITL.

Depuis l'hote, copier les certificats intermediaire et racine dans le conteneur
`sglang_qwen38-qul` :

```bash
podman cp docker/certs/opt_intranet_ca.crt \
  sglang_qwen38-qul:/tmp/opt_intranet_ca.crt

podman cp docker/certs/opt_root_ca.crt \
  sglang_qwen38-qul:/tmp/opt_root_ca.crt
```

Ouvrir ensuite un shell dans le conteneur :

```bash
podman exec -it sglang_qwen38-qul bash
```

Dans le conteneur, creer un bundle qui conserve les autorites publiques du
systeme et ajoute les autorites internes OPT :

```bash
cp /usr/lib/ssl/cert.pem /tmp/sglang-benchmark-ca.crt
printf '\n' >> /tmp/sglang-benchmark-ca.crt
cat /tmp/opt_intranet_ca.crt >> /tmp/sglang-benchmark-ca.crt
printf '\n' >> /tmp/sglang-benchmark-ca.crt
cat /tmp/opt_root_ca.crt >> /tmp/sglang-benchmark-ca.crt
```

Toujours dans le conteneur, lancer le benchmark (100 requetes, 512 tokens en
entree, 128 en sortie, concurrence 7 et 5 requetes de chauffe) :

```bash
SSL_CERT_FILE=/tmp/sglang-benchmark-ca.crt \
REQUESTS_CA_BUNDLE=/tmp/sglang-benchmark-ca.crt \
HF_HUB_OFFLINE=1 \
python3 -m sglang.benchmark.serving \
  --backend sglang \
  --base-url https://sli-ia-gen-inf-1-qul.intranet.opt:4446 \
  --ready-check-timeout-sec 0 \
  --dataset-name random-ids \
  --tokenize-prompt \
  --random-range-ratio 1 \
  --model Qwen/Qwen3.8-27B-FP8 \
  --tokenizer Qwen/Qwen3.8-27B-FP8 \
  --random-input-len 512 \
  --random-output-len 128 \
  --num-prompts 100 \
  --max-concurrency 7 \
  --warmup-requests 5 \
  --output-file /tmp/sglang-benchmark.jsonl \
  --output-details \
  --header "Authorization=Bearer $(cat /run/secrets/vllm_api_key)"
```

Le fichier detaille est ecrit dans le conteneur sous
`/tmp/sglang-benchmark.jsonl`.

Le jeu `random-ids` et `HF_HUB_OFFLINE=1` evitent tout telechargement pendant
le test. L'option `--ready-check-timeout-sec 0` est necessaire car le controle
initial de `/v1/models` realise par cette version du benchmark ne transmet pas
la cle API et provoque sinon un faux timeout. `SSL_CERT_FILE` est utilise par
le client asynchrone, tandis que `REQUESTS_CA_BUNDLE` est requis par le client
HTTP employe pour interroger `/server_info`.

### Benchmark avec reflexion active

Le benchmark natif precedent utilise `--backend sglang` et
`--tokenize-prompt` pour imposer des longueurs exactes. Il mesure efficacement
le moteur, mais contourne le chat template et ne permet donc pas de mesurer le
mode de reflexion Qwen.

Pour evaluer la reflexion, utiliser l'API OpenAI Chat et transmettre
explicitement `reasoning_effort`. Exemple avec le niveau `medium`, recommande
pour comparer qualite et cout sans appliquer immediatement le niveau maximal :

```bash
SSL_CERT_FILE=/tmp/sglang-benchmark-ca.crt \
REQUESTS_CA_BUNDLE=/tmp/sglang-benchmark-ca.crt \
HF_HUB_OFFLINE=1 \
python3 -m sglang.benchmark.serving \
  --backend sglang-oai-chat \
  --base-url https://sli-ia-gen-inf-1-qul.intranet.opt:4446 \
  --ready-check-timeout-sec 0 \
  --dataset-name random-ids \
  --random-range-ratio 1 \
  --model Qwen/Qwen3.8-27B-FP8 \
  --tokenizer Qwen/Qwen3.8-27B-FP8 \
  --random-input-len 512 \
  --random-output-len 2048 \
  --num-prompts 100 \
  --max-concurrency 4 \
  --warmup-requests 5 \
  --extra-request-body '{"reasoning_effort":"medium"}' \
  --output-file /tmp/sglang-benchmark-thinking-medium.jsonl \
  --output-details \
  --header "Authorization=Bearer $(cat /run/secrets/vllm_api_key)"
```

Le niveau peut ensuite etre remplace par `low` ou `xhigh` pour une campagne
comparative. Il faut conserver le meme jeu de prompts, la meme graine et les
memes limites de sortie entre les niveaux. Le nombre de tokens d'entree
effectivement rapporte par le serveur doit etre controle : avec le backend
OpenAI Chat, le decodage des IDs aleatoires et l'application du chat template
peuvent faire varier la longueur reelle par rapport a `--random-input-len`.

Le mode agentique reste hors du perimetre de ce benchmark : activer la
reflexion n'execute pas automatiquement des outils et ne cree pas de boucle
d'appels au modele.

### Resultats de la campagne de charge 512/128

La campagne suivante utilise 500 requetes par palier, avec exactement 512
tokens en entree et 128 tokens en sortie. Les cinq paliers ont termine avec
500 requetes reussies sur 500.

| Concurrence | Requetes/s | Sortie tok/s | Total tok/s | TTFT median | E2E mediane | TPOT moyen |
|------------:|-----------:|-------------:|------------:|------------:|------------:|-----------:|
| 1           | 0,35       | 44,24        | 221,22      | 198 ms      | 2,75 s      | 20,08 ms   |
| 4           | 1,14       | 146,52       | 732,59      | 510 ms      | 3,45 s      | 23,84 ms   |
| 7           | 1,37       | 174,85       | 874,24      | 922 ms      | 3,68 s      | 22,57 ms   |
| 12          | 1,36       | 174,61       | 873,04      | 4,57 s      | 7,33 s      | 21,79 ms   |
| 16          | 1,37       | 174,77       | 873,83      | 8,22 s      | 10,99 s     | 21,79 ms   |

Le debit maximal est atteint autour de la concurrence 7, avec environ 175
tokens generes par seconde et 874 tokens par seconde en comptant l'entree et
la sortie. Cela represente un gain de debit de generation de 3,95 par rapport
au traitement sequentiel.

Augmenter la concurrence de 7 a 12 ou 16 n'apporte plus de debit mesurable. En
revanche, le TTFT median passe de 0,92 seconde a 4,57 puis 8,22 secondes. A la
concurrence 16, la latence de bout en bout atteint 14,66 secondes au P99 et le
TTFT atteint 11,89 secondes au P99. Les requetes supplementaires attendent
donc essentiellement une place sans augmenter l'utilisation productive du
GPU.

Recommandations :

- utiliser une concurrence de 4 pour une charge interactive, avec un TTFT
  median proche de 510 ms et un debit de generation de 146,52 tokens/s ;
- utiliser une concurrence maximale de 7 lorsque le debit global est
  prioritaire, avec environ 174,85 tokens generes/s ;
- eviter les concurrences 12 et 16 sans file d'attente externe, car elles
  degradent fortement la latence sans augmenter le debit ;
- fixer `--max-running-requests` a 7 et, si possible, limiter les interactions
  prioritaires a 4 requetes simultanees au niveau applicatif.

Les resultats detailles sont conserves dans le conteneur :

```text
/tmp/sglang-benchmark-c1.jsonl
/tmp/sglang-benchmark-c4.jsonl
/tmp/sglang-benchmark-c7.jsonl
/tmp/sglang-benchmark-c12.jsonl
/tmp/sglang-benchmark-c16.jsonl
```

Ces tests utilisent la meme graine et le cache n'a pas ete vide entre les
paliers. Les paliers suivants peuvent donc beneficier du Radix Cache ou de
HiCache. Une campagne completement froide doit utiliser `--flush-cache` ou une
graine differente pour chaque palier. Cette reserve ne change pas le constat
principal : le debit plafonne clairement a partir de la concurrence 7.

### Terminaison TLS, file d'attente et backpressure HAProxy

HAProxy termine TLS sur le port publie `4446`. SGLang n'est plus publie
directement et ecoute en HTTP sur le port `30000` du reseau Compose :

```text
Clients --HTTPS:4446--> HAProxy:8443 --HTTP:30000--> SGLang
```

#### Benefices

- HAProxy absorbe les pointes courtes de trafic sans envoyer plus de 7
  requetes simultanees a SGLang ;
- les requetes excedentaires attendent une place au lieu d'augmenter sans
  benefice la concurrence du moteur ;
- la file est bornee en taille et en duree, ce qui empeche une accumulation
  illimitee et preserve la memoire ainsi que la stabilite du service ;
- les clients recoivent une erreur explicite en cas de surcharge durable et
  peuvent reessayer avec un backoff ;
- la terminaison TLS, la gestion de la file et les statistiques sont
  centralisees dans HAProxy ;
- les timeouts longs conservent la compatibilite avec les reponses OpenAI en
  streaming.

#### Parametrage de la file d'attente et du backpressure

La configuration effective dans `docker/haproxy.cfg` est :

```haproxy
defaults
    timeout queue 10s
    timeout client 15m
    timeout server 15m

backend sglang_backend
    server sglang sglang:30000 check init-addr libc,none \
        maxconn 7 maxqueue 14
```

- `maxconn 7` autorise au maximum 7 requetes HTTP actives vers SGLang ;
- `maxqueue 14` borne la file associee au serveur HAProxy, mais les tests
  montrent que des requetes peuvent egalement rester dans la file globale du
  backend ; ce parametre ne constitue donc pas, dans cette topologie, une
  limite globale stricte de 14 requetes en attente ;
- `timeout queue 10s` limite a 10 secondes le temps passe dans la file ;
- lorsqu'une requete attend plus de 10 secondes, HAProxy la retire de la file ;
- HAProxy repond alors avec HTTP 503. Cette reponse constitue le backpressure
  et indique au client qu'il doit ralentir ou reessayer plus tard, de
  preference avec un delai exponentiel aleatoire ;
- `--max-running-requests 7` applique la meme limite dans SGLang comme seconde
  protection.

#### Raison du parametrage

Les limites sont deduites de la campagne de charge 512/128 :

- `maxconn 7` : le debit plafonne a environ 175 tokens de sortie/s a partir de
  7 requetes actives ;
- `maxqueue 14` : la file absorbe environ 10 secondes de trafic au debit
  soutenu mesure de 1,37 requete/s ;
- `timeout queue 10s` : une requete qui ne trouve pas de place dans ce delai
  recoit une reponse HTTP 503 ;
- `--max-running-requests 7` cote SGLang : seconde protection pour eviter une
  concurrence interne superieure a la capacite utile mesuree ;
- `timeout client` et `timeout server` a 15 minutes : les generations longues
  et les reponses en streaming ne sont pas interrompues prematurement.

Le passage de 7 a 12 puis 16 requetes simultanees n'a apporte aucun gain de
debit : environ 175 tokens de sortie/s dans les trois cas. En revanche, le TTFT
median est passe de 0,92 seconde a 4,57 puis 8,22 secondes. La latence P99 de
bout en bout a atteint 14,66 secondes a la concurrence 16. Limiter le moteur a
7 evite donc de transformer une hausse de charge en attente interne opaque.

Au debit soutenu mesure de 1,37 requete/s, une file de 14 elements represente
environ 10 secondes de trafic. Cette taille absorbe une pointe breve, tout en
restant coherente avec `timeout queue 10s`. Une file plus grande masquerait la
saturation et produirait surtout des TTFT excessifs, sans augmenter le debit du
GPU.

#### Tests du seuil de reponse HTTP 503

Des vagues d'appels simultanes ont ete envoyees a l'API HTTPS exposee par
HAProxy. Les generations de reference utilisent `max_tokens=128` et
`ignore_eos=true` afin de maintenir une charge comparable entre les requetes.

| Requetes simultanees | HTTP 200 | HTTP 503 | Duree maximale |
|---------------------:|---------:|---------:|----------------:|
| 7                    | 7        | 0        | environ 1 s avec sorties courtes |
| 14                   | 14       | 0        | environ 4 s avec sorties courtes |
| 21                   | 21       | 0        | environ 4 s avec sorties courtes |
| 28 en sortie 128 tokens | 28    | 0        | 11,74 s |
| 29 en sortie 128 tokens | 28    | 1        | 11,81 s |
| 35 en sortie 128 tokens | 28    | 7        | 11,80 s |
| 42 en sortie 128 tokens | 28    | 14       | 11,72 s |

Le premier HTTP 503 apparait donc a 29 requetes simultanees pour cette charge
de 128 tokens. Les erreurs sont retournees apres environ 10,01 secondes, ce
qui confirme l'application de `timeout queue 10s`. SGLang execute 7 requetes a
la fois et HAProxy parvient a faire passer quatre vagues de 7 avant que le
delai de file soit depasse. La 29e requete appartient a une cinquieme vague et
expire.

Un test plus lourd a egalement ete realise avec 30 generations forcees de 512
tokens :

```text
7 reponses HTTP 200, en environ 11,7 secondes
23 reponses HTTP 503, apres environ 10 secondes
```

Dans ce cas, les sept premieres generations occupent les slots plus longtemps
que le delai maximal de file. Toutes les requetes en attente expirent donc
avant qu'un slot ne se libere.

La limite avant HTTP 503 n'est pas un nombre fixe independant de la charge :
elle depend de la duree des generations. La protection effective observee est
la combinaison de 7 slots actifs et d'une attente maximale de 10 secondes.
Pour la charge de reference a 128 tokens, la capacite mesuree est de 28 appels
simultanes sans erreur, avec apparition du premier HTTP 503 au 29e appel.

La cle privee TLS reste un secret Compose. Le conteneur HAProxy assemble le
certificat complet et la cle dans `/tmp/haproxy/sglang.pem` au demarrage ; ce
fichier temporaire est limite au conteneur et n'est pas ajoute au depot.

Les fichiers de configuration sont :

```text
docker/haproxy.cfg
docker/haproxy-secret-entrypoint.sh
docker/docker-compose-sglang.yml
```

HAProxy expose egalement son socket d'administration dans le conteneur sous
`/tmp/haproxy.sock` pour l'inspection des compteurs de file.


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

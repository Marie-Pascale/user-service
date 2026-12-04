# Déployer le user-service sur Kubernetes (kind) — guide débutante

Ce guide accompagne les fichiers de configuration ajoutés au projet. Tous les
fichiers sont **abondamment commentés** : ouvre-les pour comprendre chaque ligne.

## Ce qui a été ajouté

```
.
├── Dockerfile.prod          # Image légère pour Kubernetes (sans air ni Go)
├── kind/
│   └── kind-config.yaml     # Définition du cluster local (2 nœuds + port 8080)
├── k8s/
│   ├── configmap.yaml       # Config non sensible (CORS)
│   ├── postgres.yaml        # Base de données (StatefulSet + Service)
│   └── api.yaml             # Ton API (Deployment + Service + migrations)
└── terraform/
    ├── main.tf              # Cluster kind + namespace + Secret
    ├── variables.tf         # Paramètres modifiables
    ├── outputs.tf           # Infos affichées après apply
    └── .gitignore           # Ignore le state et le kubeconfig
```

Ton `Dockerfile` et ton `docker-compose.yml` ne sont **pas modifiés** : le
développement continue comme avant.

## ⚠️ À vérifier avant de commencer

1. **Les variables d'environnement.** Elles suivent ton code Go : `DB_HOST`,
   `DB_PORT`, `DB_SSLMODE` (ConfigMap, non sensibles) et `DB_USER`, `DB_PASSWORD`,
   `DB_NAME` (Secret). Si ton app lit d'autres variables (par ex. `JWT_SECRET`),
   ajoute-les au ConfigMap ou au Secret. Compare avec la section `environment:`
   de ton `docker-compose.yml`.
2. **Le port 8080** de ton poste doit être libre : lance `docker compose down`
   avant de commencer.
3. Le fichier `openapi.yaml` est copié dans l'image (pour `/docs`). Si ton code
   l'embarque déjà autrement, tu peux retirer cette ligne de `Dockerfile.prod`.

## Les 3 outils, en une phrase chacun

| Outil | Rôle |
|---|---|
| **kind** | Crée un cluster Kubernetes dont les nœuds sont des conteneurs Docker |
| **kubectl + fichiers `k8s/`** | Décrivent et déploient ton application dans le cluster |
| **Terraform** | Automatise la création de l'infrastructure (ici : cluster + secret) |

## Chemin A — kind + kubectl (le plus pédagogique, commence par là)

Toutes les commandes se lancent depuis la racine du projet.

```bash
# 1. Construire l'image de production
docker build -f Dockerfile.prod -t user-service:local .

# 2. Créer le cluster
kind create cluster --config kind/kind-config.yaml --name user-service

# 3. Envoyer l'image DANS le cluster (kind ne voit pas tes images Docker locales)
kind load docker-image user-service:local --name user-service

# 4. Créer le namespace
kubectl create namespace user-service

# 5. Créer le Secret (mot de passe de la base) — jamais dans un fichier versionné !
DB_PASSWORD=$(openssl rand -hex 12)
kubectl -n user-service create secret generic user-service-db \
  --from-literal=DB_USER=userservice \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --from-literal=DB_NAME=userservice

# 6. Déployer l'application
kubectl apply -f k8s/

# 7. Observer le démarrage (Ctrl+C pour quitter)
kubectl -n user-service get pods -w

# 8. Tester
curl http://localhost:8080/health      # -> {"status":"ok"}
```

Au démarrage, tu verras les pods `user-service-...` passer par l'état
`Init:0/1` : c'est l'init container qui applique les migrations. C'est normal.

## Chemin B — Terraform (il crée le cluster, le namespace et le Secret)

```bash
cd terraform
terraform init          # télécharge les providers
terraform plan          # lis attentivement ce qui va être créé
terraform apply         # tape "yes" pour confirmer
cd ..

export KUBECONFIG=$(pwd)/terraform/kubeconfig

docker build -f Dockerfile.prod -t user-service:local .
kind load docker-image user-service:local --name user-service
kubectl apply -f k8s/
curl http://localhost:8080/health
```

⚠️ N'utilise pas A et B en même temps : les deux créent un cluster
`user-service`. Pour passer de l'un à l'autre, supprime d'abord le cluster.

**Sécurité** : le mot de passe généré est stocké **en clair dans le fichier
`terraform.tfstate`** (c'est normal avec Terraform). Le `.gitignore` fourni
l'exclut : ne le committe jamais. En équipe, on utilise un backend distant
chiffré.

## Commandes kubectl à connaître

```bash
kubectl -n user-service get pods                 # liste les pods
kubectl -n user-service get all                  # vue d'ensemble
kubectl -n user-service logs deploy/user-service # logs de l'API
kubectl -n user-service logs deploy/user-service -c migrate  # logs des migrations
kubectl -n user-service describe pod <nom>       # détails + événements (très utile en cas d'erreur)
kubectl -n user-service exec -it postgres-0 -- psql -U userservice -d userservice  # shell SQL
kubectl -n user-service port-forward svc/postgres 5432:5432   # accès DBeaver sur localhost:5432
```

Pour ne plus taper `-n user-service` à chaque fois :
`kubectl config set-context --current --namespace=user-service`

## Expériences à tenter pour apprendre

- **Auto-guérison** : `kubectl -n user-service delete pod <un-pod-api>` → il est recréé.
- **Mise à l'échelle** : `kubectl -n user-service scale deploy/user-service --replicas=4`
- **Persistance** : supprime le pod `postgres-0` → il revient, tes données aussi.
- **Mise à jour du code** : après un changement, rebuild l'image avec un nouveau
  tag (ex. `user-service:v2`), `kind load docker-image ...`, change le tag dans
  `k8s/api.yaml` puis `kubectl apply -f k8s/`. Kubernetes remplace les pods un
  par un, sans coupure.

## Nettoyage

```bash
kind delete cluster --name user-service     # chemin A
cd terraform && terraform destroy           # chemin B
```

## Dépannage

| Symptôme | Cause probable |
|---|---|
| `ErrImagePull` / `ImagePullBackOff` | Image non chargée : refais `kind load docker-image ...` (et vérifie que le tag n'est pas `latest`) |
| Pod en `CrashLoopBackOff` | `kubectl logs` : souvent une variable d'environnement manquante ou mal nommée |
| `CreateContainerConfigError` | Une clé du Secret/ConfigMap n'existe pas : `kubectl describe pod` indique laquelle |
| Pod bloqué en `Init:Error` ou `Init:CrashLoopBackOff` | `kubectl logs <pod> -c migrate` : Postgres pas encore prêt (réessaie seul) ou variables `DB_*` incorrectes |
| `curl localhost:8080` refusé | Port 8080 déjà pris au moment de créer le cluster, ou `docker compose` encore actif |
| `secret "user-service-db" not found` | Étape 5 oubliée (chemin A) ou `terraform apply` non exécuté (chemin B) |

## Pour aller plus loin

Quand tout fonctionne : un **Ingress** (nginx) à la place du NodePort, des
**Helm charts** ou **Kustomize** pour gérer plusieurs environnements, et un
**Job** de migration séparé plutôt qu'un init container.
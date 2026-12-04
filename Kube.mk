# =============================================================================
# kube.mk — cibles make pour le cluster Kubernetes (kind)
# =============================================================================
# Fichier à inclure depuis ton Makefile, en ajoutant cette ligne (par exemple
# juste après `.DEFAULT_GOAL := help`) :
#
#     -include kube.mk
#
# (Le "-" devant include évite une erreur si le fichier est absent.)
# Ton `make help` listera automatiquement ces cibles, car il lit toutes les
# lignes "cible: ## description" de $(MAKEFILE_LIST), fichiers inclus compris.
#
# Pourquoi le préfixe "kube-" et pas "k8s-" ? Parce que la regex de ton `help`
# n'accepte que des lettres, "_" et "-" dans les noms de cibles : un chiffre
# (k8s) ferait disparaître la cible de la liste.
#
# IMPORTANT : ces cibles n'ont volontairement PAS la dépendance `ensure-up`,
# car elle démarrerait docker compose (et non le cluster kind).
#
# Cas B (Terraform) : fais d'abord, dans ton terminal,
#     export KUBECONFIG=$(pwd)/terraform/kubeconfig
# Cas A : rien à faire, kubectl trouve le cluster tout seul.
# =============================================================================

.PHONY: kube-build kube-load kube-deploy kube-redeploy kube-status kube-logs \
        kube-psql kube-grant-admin kube-migrate-version kube-migrate-down \
        kube-clean-db

# --- Variables (modifiables en ligne de commande : make kube-logs KUBE_NS=autre)
KUBE_NS      ?= user-service
KUBE_CLUSTER ?= user-service
KUBE_IMAGE   ?= user-service:local

# Raccourci : exécuter une commande DANS un pod de l'API.
#   "deploy/user-service" : kubectl choisit lui-même un pod du Deployment.
#   "-c api"              : cible le conteneur "api" (le pod a aussi un init
#                           container "migrate", terminé depuis longtemps).
KUBE_API_EXEC := kubectl -n $(KUBE_NS) exec deploy/user-service -c api --

# URL de connexion pour le CLI migrate. Elle est assemblée DANS le pod, à partir
# des variables DB_* déjà injectées par le ConfigMap et le Secret : on n'écrit
# donc aucun mot de passe ici (contrairement à DB_URL dans ton Makefile).
# "$$" : make transforme $$ en $, et les guillemets simples dans les recettes
# empêchent TON shell de les interpréter -> c'est le shell du pod qui le fait.
KUBE_DB_URL := postgres://$$DB_USER:$$DB_PASSWORD@$$DB_HOST:$$DB_PORT/$$DB_NAME?sslmode=$$DB_SSLMODE

## Kubernetes: image & déploiement ---------------------------------------

kube-build: ## Build the production image (Dockerfile.prod)
	docker build -f Dockerfile.prod -t $(KUBE_IMAGE) .

kube-load: ## Load the image into the kind cluster (kind cannot see local Docker images otherwise)
	kind load docker-image $(KUBE_IMAGE) --name $(KUBE_CLUSTER)

kube-deploy: ## Apply the manifests in k8s/
	kubectl apply -f k8s/

# Le tag "local" ne change jamais : `kubectl apply` ne voit donc aucune
# différence dans le Deployment et ne remplace pas les pods. D'où le
# `rollout restart`, qui les recrée (un par un, sans coupure) avec la nouvelle image.
kube-redeploy: kube-build kube-load ## Rebuild + reload the image, then restart the API pods
	kubectl -n $(KUBE_NS) rollout restart deploy/user-service
	kubectl -n $(KUBE_NS) rollout status deploy/user-service

kube-status: ## Show pods and services
	kubectl -n $(KUBE_NS) get pods,svc

kube-logs: ## Follow the API logs
	kubectl -n $(KUBE_NS) logs -f deploy/user-service -c api

## Kubernetes: base de données ------------------------------------------

# -it : "interactif" + "terminal", nécessaires pour un shell psql utilisable.
# Les guillemets simples : $POSTGRES_USER est lu dans le pod (où il existe).
kube-psql: ## Open a psql shell in the database pod
	kubectl -n $(KUBE_NS) exec -it postgres-0 -- sh -c 'psql -U "$$POSTGRES_USER" -d "$$POSTGRES_DB"'

# Équivalent de ta cible grant-admin. Différences avec l'original :
#  - `kubectl exec` remplace `docker compose exec db` ;
#  - la requête est envoyée par un pipe (stdin) pour pouvoir utiliser une
#    variable psql :'email' (insertion échappée automatiquement : plus sûr
#    qu'une concaténation dans la chaîne SQL) ;
#  - -q supprime le "INSERT 0 1" que psql affiche autrement après la requête.
#    Sans -q, ce texte rend le résultat toujours non vide, donc le test
#    "-n result" ci-dessous répondrait "granted" même si aucun utilisateur
#    ne correspond.
kube-grant-admin: ## Grant the admin role: make kube-grant-admin email=alice@example.com
	@if [ -z "$(email)" ]; then \
		echo "Error: email is required -- use \"make kube-grant-admin email=alice@example.com\""; \
		exit 1; \
	fi
	@result=$$(echo "INSERT INTO user_roles (user_id, role_id) SELECT id, '00000000-0000-0000-0000-000000000002' FROM users WHERE email = :'email' ON CONFLICT DO NOTHING RETURNING user_id;" \
		| kubectl -n $(KUBE_NS) exec -i postgres-0 -- sh -c 'psql -U "$$POSTGRES_USER" -d "$$POSTGRES_DB" -qtA -v "email=$(email)"'); \
	if [ -n "$$(echo "$$result" | tr -d '[:space:]')" ]; then \
		echo "Admin role granted to $(email)."; \
	else \
		echo "No user found with email '$(email)' (or they already had the admin role) -- check the address."; \
	fi

## Kubernetes: migrations -----------------------------------------------
# migrate-up n'existe pas ici : l'init container l'exécute à chaque démarrage
# de pod. Les cibles ci-dessous passent par un pod de l'API (qui contient le CLI).

kube-migrate-version: ## Show the current migration version
	$(KUBE_API_EXEC) sh -c 'migrate -path /app/migrations -database "$(KUBE_DB_URL)" version'

kube-migrate-down: ## Roll back the most recently applied migration
	$(KUBE_API_EXEC) sh -c 'migrate -path /app/migrations -database "$(KUBE_DB_URL)" down 1'

kube-clean-db: ## Reset the database: roll back all migrations, then reapply them
	$(KUBE_API_EXEC) sh -c 'migrate -path /app/migrations -database "$(KUBE_DB_URL)" down -all'
	$(KUBE_API_EXEC) sh -c 'migrate -path /app/migrations -database "$(KUBE_DB_URL)" up'

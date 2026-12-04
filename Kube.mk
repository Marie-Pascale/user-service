# =============================================================================
# kube.mk — targets to use when on a Kubernetes cluster (using kind)
# =============================================================================
# Note for Terraform: first run the following before using the kube targets:
#     export KUBECONFIG=$(pwd)/terraform/kubeconfig
# =============================================================================

.PHONY: kube-build kube-load kube-deploy kube-redeploy kube-status kube-logs \
        kube-psql kube-grant-admin kube-migrate-version kube-migrate-down \
        kube-clean-db

KUBE_NS      ?= user-service
KUBE_CLUSTER ?= user-service
KUBE_IMAGE   ?= user-service:local

KUBE_API_EXEC := kubectl -n $(KUBE_NS) exec deploy/user-service -c api --

KUBE_DB_URL := postgres://$$DB_USER:$$DB_PASSWORD@$$DB_HOST:$$DB_PORT/$$DB_NAME?sslmode=$$DB_SSLMODE

kube-build: ## Build the production image (Dockerfile.prod)
	docker build -f Dockerfile.prod -t $(KUBE_IMAGE) .

kube-load: ## Load the image into the kind cluster (kind cannot see local Docker images otherwise)
	kind load docker-image $(KUBE_IMAGE) --name $(KUBE_CLUSTER)

kube-deploy: ## Apply the manifests in k8s/
	kubectl apply -f k8s/

kube-redeploy: kube-build kube-load ## Rebuild + reload the image, then restart the API pods
	kubectl -n $(KUBE_NS) rollout restart deploy/user-service
	kubectl -n $(KUBE_NS) rollout status deploy/user-service

kube-status: ## Show pods and services
	kubectl -n $(KUBE_NS) get pods,svc

kube-logs: ## Follow the API logs
	kubectl -n $(KUBE_NS) logs -f deploy/user-service -c api

kube-psql: ## Open a psql shell in the database pod
	kubectl -n $(KUBE_NS) exec -it postgres-0 -- sh -c 'psql -U "$$POSTGRES_USER" -d "$$POSTGRES_DB"'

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

kube-migrate-version: ## Show the current migration version
	$(KUBE_API_EXEC) sh -c 'migrate -path /app/migrations -database "$(KUBE_DB_URL)" version'

kube-migrate-down: ## Roll back the most recently applied migration
	$(KUBE_API_EXEC) sh -c 'migrate -path /app/migrations -database "$(KUBE_DB_URL)" down 1'

kube-clean-db: ## Reset the database: roll back all migrations, then reapply them
	$(KUBE_API_EXEC) sh -c 'migrate -path /app/migrations -database "$(KUBE_DB_URL)" down -all'
	$(KUBE_API_EXEC) sh -c 'migrate -path /app/migrations -database "$(KUBE_DB_URL)" up'

# How to deploy this user-service on Kubernetes (using kind)

## Without using Terraform

From the project's root

```bash
# 1. Build the production image
docker build -f Dockerfile.prod -t user-service:local .

# 2. Create the cluster
kind create cluster --config kind/kind-config.yaml --name user-service

# 3. Send the image in the k8s cluster
kind load docker-image user-service:local --name user-service
# Alternatively
make kube-load

# 4. Create the namespace
kubectl create namespace user-service

# 5. Create the DB password (KEEP SECURE AND DO NOT COMMIT)
DB_PASSWORD=$(openssl rand -hex 12)
kubectl -n user-service create secret generic user-service-db \
  --from-literal=DB_USER=userservice \
  --from-literal=DB_PASSWORD="$DB_PASSWORD" \
  --from-literal=DB_NAME=userservice

# 6. Deploy application
kubectl apply -f k8s/
# Alternatively
make kube-deploy

# 7. Observe the cluster
kubectl -n user-service get pods -w
# Alternatively
make kube-status

# 8. Test
curl http://localhost:8080/health      # -> {"status":"ok"}
# Alternatively
make health
```

## Using Terraform

```bash
cd terraform
terraform init
terraform plan
terraform apply # Answer `yes` when prompted
cd ..

export KUBECONFIG=$(pwd)/terraform/kubeconfig

docker build -f Dockerfile.prod -t user-service:local .
kind load docker-image user-service:local --name user-service
kubectl apply -f k8s/
curl http://localhost:8080/health
```

**Security** : the generated password will be stored **in CLEAR TEXT in the
`terraform.tfstate` file**. In production, this should be exported into a
secret manager.

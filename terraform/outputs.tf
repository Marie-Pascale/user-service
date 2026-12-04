output "kubeconfig_path" {
  description = "kubeconfig file for the cluster"
  value       = abspath(kind_cluster.this.kubeconfig_path)
}

output "next_steps" {
  description = "What's next?"
  value       = <<-EOT
    1. export KUBECONFIG=${abspath(kind_cluster.this.kubeconfig_path)}
    2. docker build -f Dockerfile.prod -t user-service:local .
    3. kind load docker-image user-service:local --name ${var.cluster_name}
    4. kubectl apply -f k8s/
    5. curl http://localhost:${var.host_port}/health
  EOT
}

output "db_password" {
  value     = random_password.db.result
  sensitive = true
}

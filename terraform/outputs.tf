# =============================================================================
# outputs.tf — valeurs affichées à la fin de `terraform apply`
# =============================================================================
# Les "outputs" sont comme les valeurs de retour de ta configuration. Pratique
# pour afficher les prochaines étapes. Relis-les avec : terraform output

output "kubeconfig_path" {
  description = "Fichier kubeconfig du cluster"
  value       = abspath(kind_cluster.this.kubeconfig_path)
}

output "next_steps" {
  description = "Que faire ensuite"
  value       = <<-EOT
    1. export KUBECONFIG=${abspath(kind_cluster.this.kubeconfig_path)}
    2. docker build -f Dockerfile.prod -t user-service:local .
    3. kind load docker-image user-service:local --name ${var.cluster_name}
    4. kubectl apply -f k8s/
    5. curl http://localhost:${var.host_port}/health
  EOT
}

# Le mot de passe est marqué "sensitive" : Terraform ne l'affiche pas dans le
# terminal. Pour le voir quand même : terraform output -raw db_password
output "db_password" {
  value     = random_password.db.result
  sensitive = true
}

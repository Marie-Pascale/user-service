# =============================================================================
# variables.tf — paramètres d'entrée de la configuration
# =============================================================================
# Une variable = un paramètre modifiable sans toucher à main.tf. On l'utilise
# avec var.<nom>. Pour la changer :
#   terraform apply -var="host_port=9090"
# ou en créant un fichier terraform.tfvars contenant : host_port = 9090
# =============================================================================

variable "cluster_name" {
  description = "Nom du cluster kind"
  type        = string
  default     = "user-service"
}

variable "namespace" {
  description = "Namespace Kubernetes de l'application"
  type        = string
  default     = "user-service"
}

variable "host_port" {
  description = "Port sur TON poste pour joindre l'API (http://localhost:<host_port>)"
  type        = number
  default     = 8080   # ⚠️ s'il est déjà utilisé (ex: docker compose up), fais
                       # `docker compose down` ou choisis un autre port.
}

variable "node_port" {
  description = "nodePort du Service (doit être identique à k8s/api.yaml)"
  type        = number
  default     = 30080
}

variable "db_user" {
  description = "Nom d'utilisateur Postgres"
  type        = string
  default     = "userservice"
}

variable "db_name" {
  description = "Nom de la base de données"
  type        = string
  default     = "userservice"
}

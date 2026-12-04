variable "cluster_name" {
  description = "Kind cluster name"
  type        = string
  default     = "user-service"
}

variable "namespace" {
  description = "Kubernetes application namespace"
  type        = string
  default     = "user-service"
}

variable "host_port" {
  description = "Local port to access the API (http://localhost:<host_port>)"
  type        = number
  default     = 8080
}

variable "node_port" {
  description = "nodePort of the service Service (has to match k8s/api.yaml)"
  type        = number
  default     = 30080
}

variable "db_user" {
  description = "Postgres user name"
  type        = string
  default     = "userservice"
}

variable "db_name" {
  description = "Name of the database"
  type        = string
  default     = "userservice"
}

# =============================================================================
# main.tf — Terraform : crée le cluster kind + le namespace + le Secret
# =============================================================================
# Terraform = "infrastructure as code" : tu DÉCRIS l'état voulu, Terraform
# calcule ce qu'il faut créer/modifier/supprimer pour y arriver.
#
# Répartition des rôles dans ce projet (volontairement simple) :
#   - Terraform  -> l'INFRASTRUCTURE : cluster, namespace, secret (mot de passe)
#   - kubectl    -> l'APPLICATION : les fichiers du dossier k8s/
#
# Commandes de base :
#   terraform init      # télécharge les providers (plugins) — une seule fois
#   terraform plan      # montre ce qui SERAIT fait, sans rien changer
#   terraform apply     # applique réellement les changements
#   terraform destroy   # supprime tout ce que Terraform a créé
# =============================================================================

# ----------------------------------------------------------------------------
# Bloc "terraform" : versions requises et providers.
# Un "provider" est un plugin qui sait parler à un service (Docker, AWS, K8s...).
# ----------------------------------------------------------------------------
terraform {
  required_version = ">= 1.5"

  required_providers {
    # Crée/supprime des clusters kind.
    kind = {
      source  = "tehcyx/kind"
      version = "~> 0.8"       # "~> 0.8" = 0.8 ou plus récent, mais pas 1.0
    }
    # Crée des objets Kubernetes (namespace, secret...).
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.30"
    }
    # Génère des valeurs aléatoires (ici : le mot de passe de la base).
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

# ----------------------------------------------------------------------------
# 1) Le cluster kind
# ----------------------------------------------------------------------------
# "resource" <type> <nom_local> : un objet géré par Terraform. Le nom local
# ("this") ne sert qu'à le référencer ailleurs : kind_cluster.this.
resource "kind_cluster" "this" {
  name = var.cluster_name

  # Attend que le cluster soit réellement prêt avant de continuer (sinon la
  # création du namespace échouerait).
  wait_for_ready = true

  # Fichier kubeconfig écrit à côté de ces fichiers .tf, pour ne PAS toucher à
  # ton ~/.kube/config. Tu l'utiliseras avec :
  #   export KUBECONFIG=$(pwd)/kubeconfig
  kubeconfig_path = "${path.module}/kubeconfig"

  # Équivalent Terraform de kind/kind-config.yaml (même contenu, autre syntaxe).
  kind_config {
    kind        = "Cluster"
    api_version = "kind.x-k8s.io/v1alpha4"

    node {
      role = "control-plane"

      # Tunnel localhost:<host_port> -> nœud kind:<node_port>
      extra_port_mappings {
        container_port = var.node_port
        host_port      = var.host_port
      }
    }

    node {
      role = "worker"
    }
  }
}

# ----------------------------------------------------------------------------
# 2) Connexion au cluster pour le provider "kubernetes"
# ----------------------------------------------------------------------------
# Le provider kubernetes a besoin de savoir OÙ est le cluster et COMMENT
# s'authentifier. On lui passe les infos produites par la ressource kind_cluster.
# Terraform comprend ainsi qu'il doit créer le cluster AVANT les objets K8s.
provider "kubernetes" {
  host                   = kind_cluster.this.endpoint
  cluster_ca_certificate = kind_cluster.this.cluster_ca_certificate
  client_certificate     = kind_cluster.this.client_certificate
  client_key             = kind_cluster.this.client_key
}

# ----------------------------------------------------------------------------
# 3) Le namespace
# ----------------------------------------------------------------------------
# Un namespace est un "dossier" logique dans le cluster : il regroupe et isole
# les objets de ton application (le même nom d'objet peut exister dans 2
# namespaces différents).
resource "kubernetes_namespace_v1" "app" {
  metadata {
    name = var.namespace
  }

  # depends_on = dépendance explicite (ici déjà implicite, mais ça documente
  # l'ordre voulu).
  depends_on = [kind_cluster.this]
}

# ----------------------------------------------------------------------------
# 4) Mot de passe de la base, généré aléatoirement
# ----------------------------------------------------------------------------
# Pas de mot de passe écrit en dur dans le code : il est généré une fois et
# conservé dans le "state" Terraform (voir la note de sécurité dans le README).
# "special = false" ci-dessous : le mot de passe est assemblé dans une URL par
# la commande migrate (voir k8s/api.yaml), où les caractères spéciaux
# (@, :, /, ?) casseraient l'URL.
resource "random_password" "db" {
  length  = 24
  special = false   # lettres et chiffres uniquement (voir la note ci-dessus)
}

# ----------------------------------------------------------------------------
# 5) Le Secret Kubernetes
# ----------------------------------------------------------------------------
# Lu par k8s/postgres.yaml (secretKeyRef) et k8s/api.yaml (secretRef), sous le
# nom "user-service-db".
# Les clés ci-dessous deviennent des variables d'environnement dans les pods.
resource "kubernetes_secret_v1" "db" {
  metadata {
    name      = "user-service-db"       # DOIT correspondre aux fichiers k8s/
    namespace = kubernetes_namespace_v1.app.metadata[0].name
  }

  # Terraform encode lui-même les valeurs en base64.
  # Les noms de clés sont ceux lus par ton code Go (DB_USER, DB_PASSWORD,
  # DB_NAME). Les autres (DB_HOST, DB_PORT, DB_SSLMODE) ne sont pas
  # sensibles : elles sont dans k8s/configmap.yaml.
  data = {
    DB_USER     = var.db_user
    DB_PASSWORD = random_password.db.result
    DB_NAME     = var.db_name
  }

  type = "Opaque"   # type "générique" de Secret
}

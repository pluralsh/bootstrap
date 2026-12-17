terraform {
  required_version = ">= 1.11, < 2.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.81"
    }
    azapi = {
      source  = "Azure/azapi"
      version = "~> 2.14"
    }
    curl = {
      source  = "anschoewe/curl"
      version = "1.0.2"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.10"
    }
    random = {
      source  = "hashicorp/random"
      version = "3.6.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = ">= 3.0.0, < 4.0.0"
    }
    local = {
      source  = "hashicorp/local"
      version = "2.5.1"
    }
  }
}

provider "curl" {}

provider "random" {}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }
}

provider "kubernetes" {
  host                   = "https://${module.mgmt.cluster.cluster_fqdn}"
  cluster_ca_certificate = base64decode(module.mgmt.cluster.cluster_ca_certificate)
  client_certificate     = base64decode(module.mgmt.cluster.client_certificate)
  client_key             = base64decode(module.mgmt.cluster.client_key)
}

provider "helm" {
  kubernetes = {
    host                   = "https://${module.mgmt.cluster.cluster_fqdn}"
    cluster_ca_certificate = base64decode(module.mgmt.cluster.cluster_ca_certificate)
    client_certificate     = base64decode(module.mgmt.cluster.client_certificate)
    client_key             = base64decode(module.mgmt.cluster.client_key)
  }

  experiments = {
    manifest = false
  }
}

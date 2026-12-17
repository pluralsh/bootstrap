terraform {
  required_version = ">= 1.11, < 2.0"

  backend "azurerm" {
    storage_account_name = "{{ .Context.StorageAccount }}"
    subscription_id      = "{{ .Context.SubscriptionId }}"
    resource_group_name  = "{{ .Project }}"
    container_name       = "{{ .Bucket }}"
    key                  = "{{ .Cluster }}/bootstrap/terraform.tfstate"
  }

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
      version = "2.5.2"
    }
    plural = {
      source  = "pluralsh/plural"
      version = ">= 0.2.26"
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

  subscription_id = "{{ .Context.SubscriptionId }}"
  tenant_id       = "{{ .Context.TenantId }}"
}

# AVM and devbox node auto-provisioning share the same Azure credentials.
provider "azapi" {
  subscription_id = "{{ .Context.SubscriptionId }}"
  tenant_id       = "{{ .Context.TenantId }}"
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
}

provider "plural" {
  use_cli = var.use_cli # If you want to have a Plural stack manage your console, comment this out and use the `actor` field

  kubeconfig = {
    host                   = module.mgmt.cluster.cluster_fqdn
    cluster_ca_certificate = base64decode(module.mgmt.cluster.cluster_ca_certificate)
    client_certificate     = base64decode(module.mgmt.cluster.client_certificate)
    client_key             = base64decode(module.mgmt.cluster.client_key)
  }
}

variable "use_cli" {
  type    = bool
  default = true
}

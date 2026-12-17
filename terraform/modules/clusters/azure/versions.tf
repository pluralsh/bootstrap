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
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = ">= 2.10"
    }
    plural = {
      source  = "pluralsh/plural"
      version = ">= 0.2.26"
    }
    local = {
      source = "hashicorp/local"
    }
  }
}

provider "azurerm" {
  features {
    resource_group {
      prevent_deletion_if_contains_resources = false
    }
  }

  use_cli              = false
  use_oidc             = true
  oidc_token_file_path = "/var/run/secrets/azure/tokens/azure-identity-token"
  subscription_id      = local.identity["subscription_id"]
  tenant_id            = local.identity["tenant_id"]
  client_id            = local.identity["client_id"]
}

provider "azapi" {
  use_cli              = false
  use_oidc             = true
  oidc_token_file_path = "/var/run/secrets/azure/tokens/azure-identity-token"
  subscription_id      = local.identity["subscription_id"]
  tenant_id            = local.identity["tenant_id"]
  client_id            = local.identity["client_id"]
}

provider "plural" {}

# Separate provider for plural_cluster, kubeconfig on the default one causes a dependency cycle
# through plural_service_context data sources that the cluster depends on.
provider "plural" {
  alias = "cluster"

  kubeconfig = {
    host                   = module.aks.cluster.cluster_fqdn
    cluster_ca_certificate = base64decode(module.aks.cluster.cluster_ca_certificate)
    client_certificate     = base64decode(module.aks.cluster.client_certificate)
    client_key             = base64decode(module.aks.cluster.client_key)
  }
}

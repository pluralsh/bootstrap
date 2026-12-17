mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { exists = false }
  }
}
mock_provider "random" {}
mock_provider "azurerm" {
  mock_data "azurerm_resource_group" {
    defaults = {
      id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural"
      location = "centralus"
    }
  }
}
mock_provider "plural" {}
mock_provider "plural" {
  alias = "cluster"
}

override_data {
  target = data.plural_service_context.identity
  values = {
    configuration = <<-JSON
      {
        "client_id": "00000000-0000-0000-0000-000000000000",
        "tenant_id": "00000000-0000-0000-0000-000000000000",
        "subscription_id": "00000000-0000-0000-0000-000000000000"
      }
    JSON
  }
}

override_data {
  target = data.plural_service_context.network
  values = {
    configuration = <<-JSON
      {
        "location": "eastus",
        "sn_subnet_id": "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/shared/subnets/aks"
      }
    JSON
  }
}

variables {
  tier  = "dev"
  fleet = "testing"
}

run "workload_defaults" {
  command = plan
  module {
    source = "../../terraform/modules/clusters/azure"
  }
  assert {
    condition     = var.kubernetes_version == "1.36" && local.next_kubernetes_version == var.kubernetes_version
    error_message = "Keep the standalone module at 1.36. New Azure cluster templates select their own version."
  }
  assert {
    condition = (
      length(azurerm_federated_identity_credential.plural-runtime) == 1 &&
      length(azurerm_federated_identity_credential.external-dns) == 1 &&
      length(azurerm_federated_identity_credential.cert-manager) == 1 &&
      plural_cluster.cluster.tags.role == "workload"
    )
    error_message = "The three workload service accounts and Plural registration must be retained."
  }
}

run "workload_control_plane" {
  command = plan
  module {
    source = "../../terraform/modules/clusters/azure"
  }
  variables {
    kubernetes_version      = "1.36"
    next_kubernetes_version = "1.37"
    system_pool_vm_size     = "Standard_D4s_v3"
    node_pools = {
      first = { vm_size = "Standard_D2s_v3", node_count = 2, orchestrator_version = "1.37" }
      other = { vm_size = "Standard_D4s_v3", create_before_destroy = false }
    }
  }
  assert {
    condition     = local.next_kubernetes_version == "1.37" && var.kubernetes_version == "1.36"
    error_message = "The control plane target must differ from the node target in the first stage."
  }
}

run "workload_nodes" {
  command = plan
  module {
    source = "../../terraform/modules/clusters/azure"
  }
  variables {
    kubernetes_version        = "1.37"
    next_kubernetes_version   = "1.37"
    workload_identity_enabled = false
    container_insights_mode   = "external_rule"
  }
  assert {
    condition = (
      length(azurerm_federated_identity_credential.plural-runtime) == 0 &&
      length(azurerm_federated_identity_credential.external-dns) == 0 &&
      length(azurerm_federated_identity_credential.cert-manager) == 0
    )
    error_message = "Workload Identity opt-out must omit all three federated credentials."
  }
}

run "older_network_context" {
  command = plan
  module {
    source = "../../terraform/modules/clusters/azure"
  }
  override_data {
    target = data.plural_service_context.network
    values = {
      configuration = <<-JSON
        {
          "sn_subnet_id": "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/shared/subnets/aks"
        }
      JSON
    }
  }
  variables {
    node_resource_group          = "MC_custom"
    region                       = "westus"
    custom_ca_trust_certificates = [base64encode("sample public CA")]
    node_pools                   = {}
  }
}

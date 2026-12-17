mock_provider "azurerm" { source = "./mocks" }
mock_provider "azapi" {
  mock_resource "azapi_resource_action" {
    defaults = { output = { properties = { state = "Registered" } } }
  }
  mock_data "azapi_resource" {
    defaults = {
      exists   = true
      location = "centralus"
      output = {
        node_resource_group = "MC_plural_plural_centralus"
        system_subnet_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn"
        system_vm_size      = "Standard_D2s_v3"
      }
    }
  }
}
mock_provider "plural" {}
mock_provider "plural" { alias = "cluster" }
mock_provider "time" {}
mock_provider "random" {
  mock_resource "random_string" {
    defaults = { result = "test1234" }
  }
}

run "old_mgmt" {
  state_key = "mgmt"
  command   = apply
  module { source = "./fixtures/mgmt" }
  override_resource {
    target = module.mgmt.module.aks.azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy["green"]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural/agentPools/greenabcd" }
  }
}

run "mgmt" {
  state_key = "mgmt"
  command   = plan
  module { source = "./management" }
}

run "old_workload" {
  state_key = "workload"
  command   = apply
  module { source = "./fixtures/workload" }
  override_resource {
    target = module.aks.azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy["plural"]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural/agentPools/pluralabcd" }
  }
}

run "workload" {
  state_key = "workload"
  command   = plan
  module { source = "../../../terraform/modules/clusters/azure" }
  variables {
    tier                    = "dev"
    fleet                   = "testing"
    container_insights_mode = "disabled"
  }
  override_data {
    target = data.plural_service_context.network
    values = {
      configuration = <<-JSON
        {
          "location": "centralus",
          "sn_subnet_id": "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn"
        }
      JSON
    }
  }
  override_data {
    target = data.plural_service_context.identity
    values = {
      configuration = <<-JSON
        {"client_id": "test", "tenant_id": "test", "subscription_id": "test"}
      JSON
    }
  }
}

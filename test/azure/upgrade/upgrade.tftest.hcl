mock_provider "azurerm" { source = "./mocks" }
mock_provider "azapi" {
  mock_resource "azapi_resource_action" {
    defaults = {
      output = {
        properties = { state = "Registered" }
        # AVM decodes the credential action response during a mock apply.
        kubeconfigs = [{ value = "eyJjbHVzdGVycyI6W3siY2x1c3RlciI6eyJjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YSI6ImJXOWphdz09In19XX0=" }]
      }
    }
  }
  mock_data "azapi_resource" {
    defaults = {
      exists   = true
      location = "centralus"
      output = {
        node_resource_group = "MC_plural_plural_centralus"
        system_subnet_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn"
        system_vm_size      = "Standard_D2s_v3"
        oms_agent = {
          enabled = true
          config = {
            logAnalyticsWorkspaceResourceID = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.OperationalInsights/workspaces/plural-workspace"
          }
        }
      }
    }
  }
}
# Plan against the same 9.x state with different live add-ons. A central
# workspace catches accidental reassignment to bootstrap's default workspace.
mock_provider "azapi" {
  alias = "managed"
  mock_data "azapi_resource" {
    defaults = {
      exists   = true
      location = "centralus"
      output = {
        node_resource_group = "MC_plural_plural_centralus"
        system_subnet_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn"
        system_vm_size      = "Standard_D2s_v3"
        oms_agent = {
          enabled = true
          config = {
            useAADAuth                      = "true"
            logAnalyticsWorkspaceResourceID = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/logging/providers/Microsoft.OperationalInsights/workspaces/external"
          }
        }
      }
    }
  }
}
mock_provider "azapi" {
  alias = "disabled"
  mock_data "azapi_resource" {
    defaults = {
      exists   = true
      location = "centralus"
      output = {
        node_resource_group = "MC_plural_plural_centralus"
        system_subnet_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn"
        system_vm_size      = "Standard_D2s_v3"
        oms_agent           = { enabled = false }
      }
    }
  }
}
mock_provider "azapi" {
  alias = "absent"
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
mock_provider "null" {}
mock_provider "plural" {}
mock_provider "plural" { alias = "cluster" }
mock_provider "time" {}
mock_provider "random" {
  mock_resource "random_string" {
    defaults = { result = "test1234" }
  }
}

variables {
  tier  = "dev"
  fleet = "testing"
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

run "old_mgmt" {
  state_key = "mgmt"
  command   = apply
  module { source = "./fixtures/mgmt" }
  override_resource {
    target = module.mgmt.module.aks.azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy["green"]
    values = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural/agentPools/greenabcd" }
  }
}

run "managed_mgmt" {
  state_key = "mgmt"
  command   = plan
  module { source = "./management" }
  providers = {
    azapi   = azapi.managed
    azurerm = azurerm
    random  = random
    time    = time
  }
}

run "disabled_mgmt" {
  state_key = "mgmt"
  command   = plan
  module { source = "./management" }
  providers = {
    azapi   = azapi.disabled
    azurerm = azurerm
    random  = random
    time    = time
  }
}

run "absent_mgmt" {
  state_key = "mgmt"
  command   = plan
  module { source = "./management" }
  providers = {
    azapi   = azapi.absent
    azurerm = azurerm
    random  = random
    time    = time
  }
}

run "mgmt" {
  state_key = "mgmt"
  command   = plan
  module { source = "./management" }
}

run "apply_mgmt" {
  state_key = "mgmt"
  command   = apply
  module { source = "./management" }
}

run "replan_mgmt" {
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

run "managed_workload" {
  state_key = "workload"
  command   = plan
  module { source = "../../../terraform/modules/clusters/azure" }
  providers = {
    azapi          = azapi.managed
    azurerm        = azurerm
    random         = random
    plural         = plural
    plural.cluster = plural.cluster
  }
}

run "disabled_workload" {
  state_key = "workload"
  command   = plan
  module { source = "../../../terraform/modules/clusters/azure" }
  providers = {
    azapi          = azapi.disabled
    azurerm        = azurerm
    random         = random
    plural         = plural
    plural.cluster = plural.cluster
  }
}

run "absent_workload" {
  state_key = "workload"
  command   = plan
  module { source = "../../../terraform/modules/clusters/azure" }
  providers = {
    azapi          = azapi.absent
    azurerm        = azurerm
    random         = random
    plural         = plural
    plural.cluster = plural.cluster
  }
}

run "workload" {
  state_key = "workload"
  command   = plan
  module { source = "../../../terraform/modules/clusters/azure" }
}

run "apply_workload" {
  state_key = "workload"
  command   = apply
  module { source = "../../../terraform/modules/clusters/azure" }
}

run "replan_workload" {
  state_key = "workload"
  command   = plan
  module { source = "../../../terraform/modules/clusters/azure" }
}

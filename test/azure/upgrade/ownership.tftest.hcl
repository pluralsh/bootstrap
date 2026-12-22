# Exercise the real callers with a new resource group ID known only at apply
# (management) and an existing resource group (workload).
mock_provider "azurerm" {
  source = "./mocks"
  mock_resource "azurerm_resource_group" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural" }
  }
  mock_resource "azurerm_monitor_data_collection_rule" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Insights/dataCollectionRules/MSCI-centralus-plural" }
  }
  mock_resource "azurerm_user_assigned_identity" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ManagedIdentity/userAssignedIdentities/plural-plrl-stacks" }
  }
  mock_data "azurerm_kubernetes_cluster" {
    defaults = {
      oidc_issuer_url  = "https://issuer.invalid/"
      kubelet_identity = [{ object_id = "00000000-0000-0000-0000-000000000001" }]
      kube_config      = [{ host = "https://test.invalid", cluster_ca_certificate = "Y2E=", client_key = "bW9jaw==", client_certificate = "Y2VydA==" }]
      oms_agent        = [{ msi_auth_for_monitoring_enabled = true }]
    }
  }
}
mock_provider "azapi" {
  mock_resource "azapi_resource" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural" }
  }
  mock_resource "azapi_resource_action" {
    defaults = {
      output = {
        kubeconfigs = [{ value = "eyJjbHVzdGVycyI6W3siY2x1c3RlciI6eyJjZXJ0aWZpY2F0ZS1hdXRob3JpdHktZGF0YSI6ImJXOWphdz09In19XX0=" }]
      }
    }
  }
  mock_data "azapi_resource" {
    defaults = {
      exists   = true
      location = "centralus"
      output = {
        system_subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn"
        system_vm_size   = "Standard_D4s_v3"
        oms_agent = {
          enabled = true
          config = {
            useAADAuth                      = "true"
            logAnalyticsWorkspaceResourceID = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.OperationalInsights/workspaces/plural-workspace"
          }
        }
      }
    }
  }
}
mock_provider "plural" {}
mock_provider "plural" { alias = "cluster" }
mock_provider "time" {}
mock_provider "random" {}

override_data {
  target = data.plural_service_context.network
  values = { configuration = "{\"location\":\"centralus\",\"sn_subnet_id\":\"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn\"}" }
}
override_data {
  target = data.plural_service_context.identity
  values = { configuration = "{\"client_id\":\"test\",\"tenant_id\":\"test\",\"subscription_id\":\"test\"}" }
}

variables {
  tier                  = "dev"
  fleet                 = "testing"
  create_resource_group = true
  create_db             = false
  devbox_enabled        = false
}

run "generated_mgmt" {
  command = plan
  module { source = "../../../terraform/clouds/azure" }
  variables { resource_group_name = "" }
}

run "fresh_mgmt" {
  command = apply
  module { source = "../../../terraform/clouds/azure" }
  override_data {
    target = module.aks.data.azapi_resource.existing
    values = { exists = false, output = {} }
  }
}

run "second_mgmt" {
  command = plan
  module { source = "../../../terraform/clouds/azure" }
}

# Explicit managed restores the pre-auto state layout for each caller.
# Returning to the default must keep the rule and association.
run "owned_mgmt" {
  command = apply
  module { source = "../../../terraform/clouds/azure" }
  variables { container_insights_mode = "managed" }
}

run "resume_mgmt" {
  command = plan
  module { source = "../../../terraform/clouds/azure" }
}

run "fresh_workload" {
  command = apply
  module { source = "../../../terraform/modules/clusters/azure" }
  override_data {
    target = module.aks.data.azapi_resource.existing
    values = { exists = false, output = {} }
  }
}

run "second_workload" {
  command = plan
  module { source = "../../../terraform/modules/clusters/azure" }
}

run "owned_workload" {
  command = apply
  module { source = "../../../terraform/modules/clusters/azure" }
  variables { container_insights_mode = "managed" }
}

run "resume_workload" {
  command = plan
  module { source = "../../../terraform/modules/clusters/azure" }
}

# Use the same state for both lifecycles and a mutable-only control pool.
run "pool_baseline" {
  state_key = "pools"
  command   = apply
  module { source = "../../../terraform/modules/clusters/azure" }
  variables {
    node_pools = {
      workers = { vm_size = "Standard_D4s_v3", max_pods = 30 }
      fixed   = { vm_size = "Standard_D4s_v3", create_before_destroy = false, os_disk_type = "Managed" }
      apps    = { vm_size = "Standard_D4s_v3", node_count = 2, zones = ["1", "2"] }
    }
  }
}

run "pool_changes" {
  state_key = "pools"
  command   = plan
  module { source = "../../../terraform/modules/clusters/azure" }
  variables {
    node_pools = {
      workers = { vm_size = "Standard_D4s_v3", max_pods = 60 }
      fixed   = { vm_size = "Standard_D4s_v3", create_before_destroy = false, os_disk_type = "Ephemeral" }
      apps    = { vm_size = "Standard_D4s_v3", node_count = 3, zones = ["2", "1"] }
    }
  }
}

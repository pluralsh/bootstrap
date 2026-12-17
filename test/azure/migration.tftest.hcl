mock_provider "azurerm" {
  mock_data "azurerm_kubernetes_cluster" {
    defaults = {
      fqdn                = "plural.invalid"
      node_resource_group = "MC_custom"
      oidc_issuer_url     = "https://issuer.invalid/"
      network_profile     = [{ network_plugin = "azure", load_balancer_sku = "Standard" }]
      oms_agent           = [{ msi_auth_for_monitoring_enabled = true }]
      agent_pool_profile  = [{ name = "nodepool", vm_size = "Standard_D2s_v3" }]
      kube_config = [{
        host                   = "https://plural.invalid"
        cluster_ca_certificate = "Y2E="
        client_certificate     = "Y2VydA=="
        client_key             = "bW9jaw=="
      }]
      kubelet_identity = [{
        object_id = "00000000-0000-0000-0000-000000000001"
      }]
    }
  }
  mock_resource "azurerm_kubernetes_cluster" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural"
    }
  }
  mock_resource "azurerm_log_analytics_workspace" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.OperationalInsights/workspaces/plural-workspace"
    }
  }
}
mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = {
      exists   = true
      location = "centralus"
      output = {
        system_vm_size      = "Standard_D2s_v3"
        system_subnet_id    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourcegroups/plural/providers/Microsoft.Network/virtualNetworks/shared/subnets/aks"
        node_resource_group = "MC_custom"
        properties = {
          azurePortalFQDN = "portal.invalid"
          networkProfile = {
            networkPluginMode = "Overlay"
            networkDataplane  = "cilium"
            ipFamilies        = ["IPv4"]
            serviceCidrs      = ["10.0.0.0/16"]
            loadBalancerProfile = {
              managedOutboundIPs   = { count = 1 }
              effectiveOutboundIPs = [{ id = "ip" }]
            }
          }
        }
      }
    }
  }
}
mock_provider "random" {}

variables {
  cluster_name = "plural"
  resource_group = {
    id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural"
    location = "centralus"
    name     = "plural"
  }
  location                  = "centralus"
  subnet_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/shared/subnets/aks"
  kubernetes_version        = "1.37"
  orchestrator_version      = "1.36"
  workload_identity_enabled = true
  container_insights_mode   = "managed"
  node_pools = {
    for name in ["blue", "green", "plural", "workers", "fixed"] : name => {
      vm_size               = "Standard_D4s_v3"
      node_count            = name == "fixed" ? 2 : 3
      orchestrator_version  = name == "green" ? "1.37" : "1.36"
      create_before_destroy = name != "fixed"
    }
  }
}

# The autoscaler has moved the workload pool away from its configured starting size.
run "previous_workload" {
  command   = apply
  state_key = "workload"
  module {
    source = "./legacy"
  }
  variables {
    kubernetes_version = "1.36"
    node_pools = {
      plural = {
        vm_size              = "Standard_D2s_v3"
        orchestrator_version = "1.36"
        node_count           = 7
        enable_auto_scaling  = true
        min_count            = 1
        max_count            = 20
      }
    }
  }
  override_resource {
    target = azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy["plural"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural/agentPools/pluralabcd"
    }
  }
}

run "migrate_workload" {
  command   = plan
  state_key = "workload"
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  variables {
    kubernetes_version = "1.36"
    node_pools = {
      plural = {
        vm_size              = "Standard_D2s_v3"
        orchestrator_version = "1.36"
        node_count           = 3
        enable_auto_scaling  = true
        min_count            = 1
        max_count            = 20
      }
    }
  }
  assert {
    condition = (
      azapi_resource.rotating_pool["plural"].name == "pluralabcd" &&
      azapi_resource.rotating_pool["plural"].body.properties.vmSize == "Standard_D2s_v3" &&
      azapi_resource.rotating_pool["plural"].body.properties.enableAutoScaling &&
      azapi_resource.rotating_pool["plural"].body.properties.minCount == 1 &&
      azapi_resource.rotating_pool["plural"].body.properties.maxCount == 20 &&
      # AzAPI makes ignore_body_changes write-only, so check its input.
      contains(local.pools.plural.ignored_paths, "properties.count")
    )
    error_message = "Retain the workload pool name, VM size and scaling bounds, and leave the live count to the autoscaler."
  }
}

# Keep separate coverage for arbitrary keys and both pool replacement policies.
run "previous" {
  command   = apply
  state_key = "migration"
  module {
    source = "./legacy"
  }
  override_resource {
    target = azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy["blue"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural/agentPools/blueabcd"
    }
  }
  override_resource {
    target = azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy["green"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural/agentPools/greenabcd"
    }
  }
  override_resource {
    target = azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy["plural"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural/agentPools/pluralabcd"
    }
  }
  override_resource {
    target = azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy["workers"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural/agentPools/workersabcd"
    }
  }
  override_resource {
    target = azurerm_kubernetes_cluster_node_pool.node_pool_create_after_destroy["fixed"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural/agentPools/fixed"
    }
  }
}

run "migrate" {
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  command   = plan
  state_key = "migration"
  assert {
    condition = (
      output.aks_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural" &&
      alltrue([for k, pool in azapi_resource.rotating_pool : pool.name == "${k}abcd"]) &&
      azapi_resource.fixed_pool["fixed"].name == "fixed" &&
      azurerm_log_analytics_workspace.main.id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.OperationalInsights/workspaces/plural-workspace" &&
      output.kubelet_identity[0].object_id == "00000000-0000-0000-0000-000000000001"
    )
    error_message = "The migration must carry forward the cluster, generated and fixed pool names, workspace and kubelet identity."
  }
  assert {
    condition = (
      output.cluster.cluster_fqdn == "plural.invalid" &&
      output.cluster.host == "https://plural.invalid" &&
      output.cluster.node_resource_group == "MC_custom" &&
      output.oidc_issuer_url == "https://issuer.invalid/" &&
      issensitive(output.cluster) && length(keys(output.cluster)) == 42 &&
      base64decode(output.cluster.cluster_ca_certificate) == "ca" &&
      base64decode(output.cluster.client_certificate) == "cert" &&
      base64decode(output.cluster.client_key) == "mock"
    )
    error_message = "Management consumers need the sensitive 9.x result with base64-encoded user credentials."
  }
  assert {
    condition = (
      output.cluster.cluster_portal_fqdn == "portal.invalid" &&
      output.cluster.network_profile[0].network_plugin_mode == "overlay" &&
      output.cluster.network_profile[0].ebpf_data_plane == "cilium" &&
      output.cluster.network_profile[0].load_balancer_sku == "standard" &&
      output.cluster.network_profile[0].load_balancer_profile[0].managed_outbound_ip_count == 1 &&
      contains(output.cluster.network_profile[0].load_balancer_profile[0].effective_outbound_ips, "ip")
    )
    error_message = "Keep the Azure portal FQDN and the nested network profile available for management consumers."
  }
}

run "prevent_system_resize" {
  command   = plan
  state_key = "migration"
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  variables {
    system_pool_vm_size = "Standard_D4s_v3"
  }
  expect_failures = [output.cluster]
}

run "prevent_subnet_change" {
  command   = plan
  state_key = "migration"
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  variables {
    subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/shared/subnets/other"
  }
  expect_failures = [output.cluster]
}

run "prevent_legacy_auth_upgrade" {
  command   = plan
  state_key = "migration"
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  override_data {
    target = data.azurerm_kubernetes_cluster.current
    values = {
      kube_config = [{ host = "https://plural.invalid" }]
      oms_agent   = [{ msi_auth_for_monitoring_enabled = false }]
    }
  }
  expect_failures = [output.cluster]
}

run "disable_legacy_monitoring" {
  command   = plan
  state_key = "migration"
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  variables {
    container_insights_mode = "disabled"
  }
  override_data {
    target = data.azurerm_kubernetes_cluster.current
    values = {
      kube_config = [{ host = "https://plural.invalid" }]
      oms_agent   = [{ msi_auth_for_monitoring_enabled = false }]
    }
  }
  assert {
    condition = (
      output.cluster.oms_agent == null && !output.cluster.oms_agent_enabled &&
      output.cluster.azurerm_log_analytics_workspace_name == "plural-workspace" &&
      length(azurerm_monitor_data_collection_rule.container_insights) == 0
    )
    error_message = "The legacy transition must turn off monitoring and retain the original workspace."
  }
}

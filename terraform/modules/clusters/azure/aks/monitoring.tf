locals {
  preserve_monitoring    = var.container_insights_mode == "preserve"
  manage_monitoring_auth = contains(["managed", "external_rule"], var.container_insights_mode)
  existing_oms_agent     = try(local.existing.oms_agent, null)
  oms_agent_enabled      = local.preserve_monitoring ? try(local.existing_oms_agent.enabled, false) : local.manage_monitoring_auth
}

# The previous AKS module created both by default, in the resource group's region.
resource "azurerm_log_analytics_workspace" "main" {
  name                = "${var.cluster_name}-workspace"
  location            = var.resource_group.location
  resource_group_name = var.resource_group.name
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

resource "azurerm_log_analytics_solution" "main" {
  solution_name         = "ContainerInsights"
  location              = azurerm_log_analytics_workspace.main.location
  resource_group_name   = azurerm_log_analytics_workspace.main.resource_group_name
  workspace_name        = azurerm_log_analytics_workspace.main.name
  workspace_resource_id = azurerm_log_analytics_workspace.main.id

  plan {
    publisher = "Microsoft"
    product   = "OMSGallery/ContainerInsights"
  }
}

# Managed-identity Container Insights needs a data collection rule and association.
# AVM's onboard_monitoring also installs managed Prometheus, which bootstrap doesn't use.
resource "azurerm_monitor_data_collection_rule" "container_insights" {
  count = var.container_insights_mode == "managed" ? 1 : 0

  name                = "MSCI-${var.location}-${var.cluster_name}"
  resource_group_name = var.resource_group.name
  # The rule must share the destination workspace's region, even for a remote cluster.
  location = azurerm_log_analytics_workspace.main.location
  kind     = "Linux"

  destinations {
    log_analytics {
      name                  = "workspace"
      workspace_resource_id = azurerm_log_analytics_workspace.main.id
    }
  }

  data_flow {
    streams      = ["Microsoft-ContainerInsights-Group-Default"]
    destinations = ["workspace"]
  }

  data_sources {
    extension {
      name           = "ContainerInsightsExtension"
      extension_name = "ContainerInsights"
      streams        = ["Microsoft-ContainerInsights-Group-Default"]
      extension_json = jsonencode({
        dataCollectionSettings = {
          interval               = "1m"
          namespaceFilteringMode = "Off"
          enableContainerLogV2   = true
        }
      })
    }
  }
}

resource "azurerm_monitor_data_collection_rule_association" "container_insights" {
  count = var.container_insights_mode == "managed" ? 1 : 0

  name                    = "msci-${var.cluster_name}"
  target_resource_id      = module.cluster.resource_id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.container_insights[0].id
}

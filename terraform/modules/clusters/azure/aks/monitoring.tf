# A moved 9.2.0 name keeper has triggers_replace but no input. Keep that
# distinction across plans. A live AKS lookup can be unknown at plan time,
# and existence alone cannot distinguish a cluster whose rule we already own.
resource "terraform_data" "container_insights" {
  # Explicitly taking ownership retires the keeper, so returning to auto
  # later cannot delete the newly managed rule and association.
  count = var.container_insights_mode == "managed" ? 0 : 1
  input = var.container_insights_mode == "auto" ? "managed" : "preserve"

  lifecycle {
    ignore_changes = [input, triggers_replace]

    # A migrated record can outlive AKS. Guard the record so creating one
    # never defers the cluster lookup until apply.
    postcondition {
      condition = data.azapi_resource.existing.exists || (
        var.container_insights_mode == "auto" ? self.input == "managed" : var.container_insights_mode != "preserve"
      )
      error_message = "Cannot preserve Container Insights because the AKS cluster was not found. Check the cluster name and resource group. To recreate it, set container_insights_mode to managed, external_rule or disabled."
    }
  }
}

locals {
  monitoring_mode = (
    var.container_insights_mode == "auto"
    ? coalesce(terraform_data.container_insights[0].input, "preserve")
    : var.container_insights_mode
  )

  preserve_monitoring    = local.monitoring_mode == "preserve"
  manage_monitoring_auth = contains(["managed", "external_rule"], local.monitoring_mode)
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
  count = local.monitoring_mode == "managed" ? 1 : 0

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
  count = local.monitoring_mode == "managed" ? 1 : 0

  name                    = "msci-${var.cluster_name}"
  target_resource_id      = module.cluster.resource_id
  data_collection_rule_id = azurerm_monitor_data_collection_rule.container_insights[0].id
}

# Minimal 9.x addresses for an in-memory migration rehearsal. Every provider is mocked.
terraform {
  required_providers {
    azapi = { source = "Azure/azapi" }
  }
}

variable "kubernetes_version" {
  type = string
}

variable "orchestrator_version" {
  type = string
}

variable "node_pools" {
  type = map(object({
    vm_size               = string
    node_count            = number
    orchestrator_version  = string
    create_before_destroy = optional(bool, true)
    enable_auto_scaling   = optional(bool, false)
    min_count             = optional(number)
    max_count             = optional(number)
  }))
}

resource "azurerm_kubernetes_cluster" "main" {
  name                = "plural"
  resource_group_name = "plural"
  location            = "centralus"
  dns_prefix          = "plural"
  kubernetes_version  = var.kubernetes_version
  default_node_pool {
    name                 = "nodepool"
    node_count           = 2
    vm_size              = "Standard_D2s_v3"
    orchestrator_version = var.orchestrator_version
  }
  identity {
    type = "SystemAssigned"
  }
}

resource "azapi_update_resource" "aks_cluster_post_create" {
  type        = "Microsoft.ContainerService/managedClusters@2024-02-01"
  resource_id = azurerm_kubernetes_cluster.main.id
  body        = { properties = { kubernetesVersion = var.kubernetes_version } }
}

resource "azurerm_kubernetes_cluster_node_pool" "node_pool_create_before_destroy" {
  for_each              = { for key, pool in var.node_pools : key => pool if pool.create_before_destroy }
  kubernetes_cluster_id = azurerm_kubernetes_cluster.main.id
  name                  = "${each.key}abcd"
  vm_size               = each.value.vm_size
  node_count            = each.value.node_count
  orchestrator_version  = each.value.orchestrator_version
  auto_scaling_enabled  = each.value.enable_auto_scaling
  min_count             = each.value.min_count
  max_count             = each.value.max_count
}

resource "azurerm_kubernetes_cluster_node_pool" "node_pool_create_after_destroy" {
  for_each              = { for key, pool in var.node_pools : key => pool if !pool.create_before_destroy }
  kubernetes_cluster_id = azurerm_kubernetes_cluster.main.id
  name                  = each.key
  vm_size               = each.value.vm_size
  node_count            = each.value.node_count
  orchestrator_version  = each.value.orchestrator_version
}

resource "azurerm_log_analytics_workspace" "main" {
  count               = 1
  name                = "plural-workspace"
  location            = "centralus"
  resource_group_name = "plural"
  sku                 = "PerGB2018"
  retention_in_days   = 30
}

resource "azurerm_log_analytics_solution" "main" {
  count                 = 1
  solution_name         = "ContainerInsights"
  location              = "centralus"
  resource_group_name   = "plural"
  workspace_name        = azurerm_log_analytics_workspace.main[0].name
  workspace_resource_id = azurerm_log_analytics_workspace.main[0].id
  plan {
    publisher = "Microsoft"
    product   = "OMSGallery/ContainerInsights"
  }
}

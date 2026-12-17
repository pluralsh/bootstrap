# AVM's own moved block completes the AzureRM -> AzAPI migration. Keep the
# original module.aks address in both callers so this also covers generated repos.
moved {
  from = azurerm_kubernetes_cluster.main
  to   = module.cluster.azurerm_kubernetes_cluster.this
}

moved {
  from = azurerm_kubernetes_cluster_node_pool.node_pool
  to   = azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy
}

moved {
  from = azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy
  to   = azapi_resource.rotating_pool
}

moved {
  from = azurerm_kubernetes_cluster_node_pool.node_pool_create_after_destroy
  to   = azapi_resource.fixed_pool
}

# AKS 9.2.0 recorded the name even when monitoring was disabled.
moved {
  from = null_resource.kubernetes_cluster_name_keeper
  to   = terraform_data.container_insights[0]
}

moved {
  from = azurerm_log_analytics_workspace.main[0]
  to   = azurerm_log_analytics_workspace.main
}

moved {
  from = azurerm_log_analytics_solution.main[0]
  to   = azurerm_log_analytics_solution.main
}

# AVM updates the Kubernetes version itself. The old patch points at the live cluster.
removed {
  from = azapi_update_resource.aks_cluster_post_create
  lifecycle {
    destroy = false
  }
}

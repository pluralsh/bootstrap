module "aks" {
  source = "./aks"

  cluster_name                 = var.cluster
  resource_group               = data.azurerm_resource_group.default
  location                     = coalesce(try(local.network.location, null), var.region, data.azurerm_resource_group.default.location)
  subnet_id                    = local.network.sn_subnet_id
  kubernetes_version           = local.next_kubernetes_version
  orchestrator_version         = var.kubernetes_version
  system_pool_vm_size          = var.system_pool_vm_size
  node_resource_group          = var.node_resource_group
  workload_identity_enabled    = var.workload_identity_enabled
  container_insights_mode      = var.container_insights_mode
  custom_ca_trust_certificates = var.custom_ca_trust_certificates

  node_pools = {
    for name, pool in var.node_pools : name => merge(pool, {
      orchestrator_version = var.kubernetes_version
    })
  }
}

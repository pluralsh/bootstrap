locals {
  node_pool_add = {
    (local.active_node_group) = {
      orchestrator_version = local.node_orchestrator_version,
      node_taints          = local.upgrading ? ["platform.plural.sh/draining=true:NoSchedule"] : [],
      node_labels = local.upgrading ? {} : {
        "platform.plural.sh/stack-runner" = "true"
      },
    },
    (local.drain_node_group) = {
      orchestrator_version = local.next_kubernetes_version,
      node_labels = local.upgrading ? {
        "platform.plural.sh/stack-runner" = "true"
      } : {},
    }
  }

  full_node_pools = { for k, v in var.node_pools : k => merge(v, try(lookup(local.node_pool_add, k), {})) if k != local.drain_node_group || local.upgrading == true }
}

module "aks" {
  # Pin 9.2.0 directly because the Terraform Registry no longer serves the retired module.
  source = "git::https://github.com/Azure/terraform-azurerm-aks.git?ref=a35c7f8216790eea8a8e33a32ae548862b02e98f"

  kubernetes_version   = local.next_kubernetes_version
  orchestrator_version = local.node_orchestrator_version
  cluster_name         = var.cluster_name
  location             = local.resource_group.location
  resource_group_name  = local.resource_group.name
  location             = local.resource_group.location
  prefix               = var.cluster_name
  os_disk_size_gb      = 60
  sku_tier             = "Standard"
  rbac_aad             = false
  vnet_subnet_id       = azurerm_subnet.network.id
  node_pools           = { for name, pool in local.full_node_pools : name => merge(pool, { name = name, vnet_subnet_id = azurerm_subnet.network.id }) }

  ebpf_data_plane     = "cilium"
  network_plugin_mode = "overlay"
  network_plugin      = "azure"

  role_based_access_control_enabled = true

  workload_identity_enabled = var.workload_identity_enabled
  oidc_issuer_enabled       = var.workload_identity_enabled

  # devbox homes are Azure managed disks, seeded and moved between zones through VolumeSnapshots
  storage_profile_enabled                     = true
  storage_profile_disk_driver_enabled         = true
  storage_profile_snapshot_controller_enabled = true
}

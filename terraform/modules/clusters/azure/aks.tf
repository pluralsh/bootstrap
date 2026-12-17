module "aks" {
  # Pin 9.2.0 directly because the Terraform Registry no longer serves the retired module.
  source = "git::https://github.com/Azure/terraform-azurerm-aks.git?ref=a35c7f8216790eea8a8e33a32ae548862b02e98f"

  kubernetes_version   = local.next_kubernetes_version
  orchestrator_version = local.node_orchestrator_version
  cluster_name         = var.cluster
  resource_group_name  = data.azurerm_resource_group.default.name
  location             = local.network.location
  prefix               = var.cluster
  os_disk_size_gb      = 60
  sku_tier             = "Standard"
  rbac_aad             = false
  vnet_subnet_id       = local.network.sn_subnet_id
  node_pools = {
    for name, pool in var.node_pools : name => merge(pool, {
      name                 = name
      vnet_subnet_id       = local.network.sn_subnet_id
      orchestrator_version = local.node_orchestrator_version
    })
  }

  ebpf_data_plane     = "cilium"
  network_plugin_mode = "overlay"
  network_plugin      = "azure"

  role_based_access_control_enabled = true

  workload_identity_enabled = var.workload_identity_enabled
  oidc_issuer_enabled       = var.workload_identity_enabled
}

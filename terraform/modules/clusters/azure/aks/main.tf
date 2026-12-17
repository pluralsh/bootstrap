locals {
  # Use a stable API for both the system and additional pools.
  cluster_type    = "Microsoft.ContainerService/managedClusters@2026-07-01"
  agent_pool_type = "Microsoft.ContainerService/managedClusters/agentPools@2026-07-01"
  existing        = data.azapi_resource.existing.output
}

# AKS now requires larger system VMs for new pools. Preserve the running SKU
# on upgrades, including when a user regenerates an existing stack manifest.
# Only a 404 counts as a new cluster. Permission and transport errors must fail.
data "azapi_resource" "existing" {
  type             = local.cluster_type
  parent_id        = var.resource_group.id
  name             = var.cluster_name
  ignore_not_found = true
  response_export_values = {
    system_vm_size      = "properties.agentPoolProfiles[?name == 'nodepool'].vmSize | [0]"
    system_subnet_id    = "properties.agentPoolProfiles[?name == 'nodepool'].vnetSubnetID | [0]"
    node_resource_group = "properties.nodeResourceGroup"
    oms_agent           = "properties.addonProfiles.omsagent.{enabled: enabled, config: config}"
  }
}

module "cluster" {
  source  = "Azure/avm-res-containerservice-managedcluster/azurerm"
  version = "0.11.0"

  name               = var.cluster_name
  dns_prefix         = var.cluster_name
  parent_id          = var.resource_group.id
  location           = var.location
  kubernetes_version = var.kubernetes_version
  enable_telemetry   = false
  sku                = { name = "Base", tier = "Standard" }
  resource_types = {
    containerservice_managed_clusters             = local.cluster_type
    containerservice_managed_clusters_agent_pools = local.agent_pool_type
  }

  # Keep the AzureRM operation windows. AzAPI defaults to 30 minutes.
  timeouts = {
    create = "90m"
    update = "90m"
    delete = "90m"
  }

  # AzAPI only preserves ignored properties present in the request. Supply the
  # AKS defaults for creation, then keep the live group and NAP settings below.
  node_resource_group = coalesce(
    try(local.existing.node_resource_group, null),
    var.node_resource_group,
    "MC_${var.resource_group.name}_${var.cluster_name}_${var.location}"
  )
  node_provisioning_profile = { mode = "Manual" }

  enable_rbac            = true
  disable_local_accounts = false
  managed_identities     = { system_assigned = true }

  # Once enabled, AKS won't allow OIDC to be turned off.
  oidc_issuer_profile = var.workload_identity_enabled ? { enabled = true } : null
  security_profile = {
    workload_identity            = { enabled = var.workload_identity_enabled }
    custom_ca_trust_certificates = var.custom_ca_trust_certificates
  }

  network_profile = {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_dataplane   = "cilium"
    network_policy      = "cilium"
    load_balancer_sku   = "standard"
    outbound_type       = "loadBalancer"
  }

  default_agent_pool = {
    name                 = "nodepool"
    type                 = "VirtualMachineScaleSets"
    vm_size              = coalesce(try(local.existing.system_vm_size, null), var.system_pool_vm_size, "Standard_D4s_v3")
    node_labels          = var.system_pool_labels
    count_of             = 2
    enable_auto_scaling  = false
    os_disk_size_gb      = 60
    os_disk_type         = "Managed"
    vnet_subnet_id       = var.subnet_id
    orchestrator_version = var.orchestrator_version
    upgrade_settings = {
      max_surge                     = "10%"
      node_soak_duration_in_minutes = 0
    }
  }

  # Devbox homes move between zones via Azure Disk VolumeSnapshots.
  storage_profile = {
    disk_csi_driver     = { enabled = true }
    file_csi_driver     = { enabled = true }
    snapshot_controller = { enabled = true }
  }

  addon_profile_oms_agent = local.manage_monitoring_auth ? {
    enabled = true
    config = {
      log_analytics_workspace_resource_id = azurerm_log_analytics_workspace.main.id
      use_aad_auth                        = true
    }
  } : null

  # AVM's typed OMS input always writes useAADAuth. The raw profile preserves
  # an omitted flag and lets us leave an absent add-on out of the request.
  addon_profiles_extra = merge(
    local.preserve_monitoring && local.existing_oms_agent != null ? { omsagent = local.existing_oms_agent } : null,
    var.container_insights_mode == "disabled" ? { omsagent = { enabled = false } } : null
  )

  # A node resource group mismatch would replace the cluster. Devbox NAP is
  # enabled separately after feature registration and subnet IAM.
  ignore_body_changes = {
    containerservice_managed_clusters = ["properties.nodeResourceGroup", "properties.nodeProvisioningProfile"]
  }
}

locals {
  # Only hand off the runner when a minor upgrade switches between configured pools.
  # Patch upgrades and single-colour installations must keep a schedulable runner.
  colours      = ["blue", "green"]
  current_pool = local.colours[tonumber(split(".", var.kubernetes_version)[1]) % 2]
  target_pool  = local.colours[tonumber(split(".", local.next_kubernetes_version)[1]) % 2]
  blue_green   = alltrue([for name in local.colours : contains(keys(var.node_pools), name)])
  handoff      = local.blue_green && local.current_pool != local.target_pool
  runner_label = "platform.plural.sh/stack-runner"
  drain_taint  = "platform.plural.sh/draining=true:NoSchedule"

  runner_pools = {
    for name, pool in var.node_pools : name => {
      orchestrator_version = local.handoff && name == local.target_pool ? local.next_kubernetes_version : var.kubernetes_version
      node_labels = merge(
        { for k, v in coalesce(try(pool.node_labels, null), {}) : k => v if k != local.runner_label },
        !local.blue_green || name == local.target_pool ? { (local.runner_label) = "true" } : {}
      )
      node_taints = distinct(concat(
        coalesce(try(pool.node_taints, null), []),
        local.handoff && name == local.current_pool ? [local.drain_taint] : []
      ))
    } if contains(local.colours, name)
  }

  full_node_pools = {
    for name, pool in var.node_pools : name => merge(
      pool,
      { orchestrator_version = coalesce(try(pool.orchestrator_version, null), var.kubernetes_version) },
      try(local.runner_pools[name], {})
    ) if !local.blue_green || !contains(local.colours, name) || name == local.current_pool || local.handoff
  }

  # The Linux stack job selects runner nodes and has no dedicated-pool tolerations.
  # Keep a fallback when custom pools are empty, tainted or scaled to zero.
  has_runner_pool = anytrue([
    for pool in local.full_node_pools :
    try(pool.node_labels[local.runner_label], null) == "true" &&
    (try(pool.enable_auto_scaling, false) == true || try(pool.node_count, null) != 0) &&
    alltrue([for taint in coalesce(try(pool.node_taints, null), []) : !can(regex(":(NoSchedule|NoExecute)$", taint))])
  ])
}

module "aks" {
  source = "../../modules/clusters/azure/aks"

  cluster_name         = var.cluster_name
  resource_group       = local.rg
  location             = azurerm_virtual_network.network.location
  subnet_id            = azurerm_subnet.network.id
  kubernetes_version   = local.next_kubernetes_version
  orchestrator_version = var.kubernetes_version
  system_pool_vm_size  = var.system_pool_vm_size
  node_resource_group  = var.node_resource_group
  # AzAPI merges labels on update. An explicit false clears a previous fallback.
  system_pool_labels           = { (local.runner_label) = tostring(!local.has_runner_pool) }
  node_pools                   = local.full_node_pools
  workload_identity_enabled    = var.workload_identity_enabled
  container_insights_mode      = var.container_insights_mode
  custom_ca_trust_certificates = var.custom_ca_trust_certificates
  include_network_metadata     = true
}

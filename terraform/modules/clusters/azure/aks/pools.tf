# AVM's agent_pools map nests each pool in a child module and uses one lifecycle
# for all pools. Use its data-only interface so moved blocks can retain arbitrary
# 9.x for_each keys, generated names and per-pool replacement policies.
module "pool" {
  source  = "Azure/avm-res-containerservice-managedcluster/azurerm//modules/agentpool"
  version = "0.11.0"

  for_each = var.node_pools

  output_data_only      = true
  enable_telemetry      = false
  create_before_destroy = each.value.create_before_destroy
  name                  = each.key
  location              = var.location
  parent_id             = module.cluster.resource_id
  vnet_subnet_id        = var.subnet_id
  type                  = "VirtualMachineScaleSets"
  vm_size               = each.value.vm_size
  orchestrator_version  = each.value.orchestrator_version

  mode                          = each.value.mode
  os_type                       = each.value.os_type
  os_disk_type                  = each.value.os_disk_type
  scale_down_mode               = each.value.scale_down_mode
  scale_set_priority            = each.value.priority
  enable_auto_scaling           = each.value.enable_auto_scaling
  min_count                     = each.value.enable_auto_scaling ? each.value.min_count : null
  max_count                     = each.value.enable_auto_scaling ? each.value.max_count : null
  max_pods                      = each.value.max_pods
  node_labels                   = each.value.node_labels
  node_taints                   = each.value.node_taints
  tags                          = each.value.tags
  availability_zones            = each.value.zones
  capacity_reservation_group_id = each.value.capacity_reservation_group_id
  enable_encryption_at_host     = each.value.enable_host_encryption
  enable_fips                   = each.value.fips_enabled
  enable_node_public_ip         = each.value.enable_node_public_ip
  enable_ultra_ssd              = each.value.ultra_ssd_enabled
  gpu_instance_profile          = each.value.gpu_instance
  host_group_id                 = each.value.host_group_id
  kubelet_disk_type             = each.value.kubelet_disk_type
  message_of_the_day            = each.value.message_of_the_day
  node_public_ip_prefix_id      = each.value.node_public_ip_prefix_id
  os_disk_size_gb               = each.value.os_disk_size_gb
  os_sku                        = each.value.os_sku
  pod_subnet_id                 = each.value.pod_subnet_id
  proximity_placement_group_id  = each.value.proximity_placement_group_id
  scale_set_eviction_policy     = each.value.eviction_policy
  spot_max_price                = each.value.spot_max_price
  upgrade_settings              = each.value.upgrade_settings
  workload_runtime              = each.value.workload_runtime

  creation_data = each.value.snapshot_id == null ? null : {
    source_resource_id = each.value.snapshot_id
  }
  kubelet_config = each.value.kubelet_config == null ? null : merge(each.value.kubelet_config, {
    cpu_cfs_quota = each.value.kubelet_config.cpu_cfs_quota_enabled
    pod_max_pids  = each.value.kubelet_config.pod_max_pid
  })
  linux_os_config = each.value.linux_os_config == null ? null : merge(each.value.linux_os_config, {
    sysctls = each.value.linux_os_config.sysctl_config == null ? null : merge(each.value.linux_os_config.sysctl_config, {
      net_ipv4_tcpkeepalive_intvl = try(each.value.linux_os_config.sysctl_config.net_ipv4_tcp_keepalive_intvl, null)
      net_ipv4_ip_local_port_range = try(format("%s %s",
        each.value.linux_os_config.sysctl_config.net_ipv4_ip_local_port_range_min,
        each.value.linux_os_config.sysctl_config.net_ipv4_ip_local_port_range_max
      ), null)
    })
  })
  network_profile = try(each.value.node_network_profile.node_public_ip_tags, null) == null ? null : {
    node_public_ip_tags = [
      for k, v in each.value.node_network_profile.node_public_ip_tags : { ip_tag_type = k, tag = v }
    ]
  }
}

locals {
  pools = {
    for name, pool in var.node_pools : name => {
      rotating = pool.create_before_destroy
      # AVM omits count when min/max are set. Seed the requested size on create
      # and let the autoscaler own subsequent changes, including scale to zero.
      body = {
        # AzAPI validates the body before removing nulls. Drop unused preview
        # fields, including seccompDefault and maxBlockedNodes in nested objects.
        properties = merge(
          { for k, v in module.pool[name].body_properties : k => v if k == "vnetSubnetID" || v != null },
          {
            count           = coalesce(pool.node_count, pool.enable_auto_scaling ? pool.min_count : null, 1)
            kubeletConfig   = try({ for k, v in module.pool[name].body_properties.kubeletConfig : k => v if v != null }, null)
            upgradeSettings = try({ for k, v in module.pool[name].body_properties.upgradeSettings : k => v if v != null }, null)
          }
        )
      }
      ignored_paths = pool.enable_auto_scaling ? ["properties.count"] : null
    }
  }
}

# AzureRM rotated pools when these settings changed. Compare configured values
# across runs because Azure fills in omitted fields (e.g. maxPods) on refresh.
# Creating the record during migration establishes a baseline without rotating
# the existing pool. Keep AzAPI's vmSize check for the first plan as well.
resource "terraform_data" "pool_settings" {
  for_each = var.node_pools

  input = {
    capacity_reservation_group_id = each.value.capacity_reservation_group_id
    enable_host_encryption        = each.value.enable_host_encryption
    enable_node_public_ip         = each.value.enable_node_public_ip
    eviction_policy               = each.value.eviction_policy
    fips_enabled                  = each.value.fips_enabled
    gpu_instance                  = each.value.gpu_instance
    host_group_id                 = each.value.host_group_id
    kubelet_config                = each.value.kubelet_config
    linux_os_config               = each.value.linux_os_config
    max_pods                      = each.value.max_pods
    message_of_the_day            = each.value.message_of_the_day
    node_public_ip_prefix_id      = each.value.node_public_ip_prefix_id
    os_disk_size_gb               = each.value.os_disk_size_gb
    os_disk_type                  = each.value.os_disk_type
    os_type                       = each.value.os_type
    pod_subnet_id                 = each.value.pod_subnet_id
    priority                      = each.value.priority
    proximity_placement_group_id  = each.value.proximity_placement_group_id
    snapshot_id                   = each.value.snapshot_id
    spot_max_price                = each.value.spot_max_price
    subnet_id                     = lower(var.subnet_id)
    ultra_ssd_enabled             = each.value.ultra_ssd_enabled
    zones                         = each.value.zones
  }
}

resource "azapi_resource" "rotating_pool" {
  for_each = { for name, pool in local.pools : name => pool if pool.rotating }

  type                   = local.agent_pool_type
  name                   = "${each.key}${substr(sha256(uuid()), 0, 4)}"
  parent_id              = module.cluster.resource_id
  body                   = each.value.body
  ignore_body_changes    = each.value.ignored_paths
  ignore_null_property   = true
  response_export_values = []
  replace_triggers_refs  = ["properties.vmSize"]
  locks                  = [module.cluster.resource_id]

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  lifecycle {
    create_before_destroy = true
    ignore_changes        = [name]
    replace_triggered_by  = [terraform_data.pool_settings[each.key]]
  }

  # The control plane must finish upgrading before a new pool can use its version.
  depends_on = [module.cluster]
}

resource "azapi_resource" "fixed_pool" {
  for_each = { for name, pool in local.pools : name => pool if !pool.rotating }

  type                   = local.agent_pool_type
  name                   = each.key
  parent_id              = module.cluster.resource_id
  body                   = each.value.body
  ignore_body_changes    = each.value.ignored_paths
  ignore_null_property   = true
  response_export_values = []
  replace_triggers_refs  = ["properties.vmSize"]
  locks                  = [module.cluster.resource_id]

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  lifecycle {
    replace_triggered_by = [terraform_data.pool_settings[each.key]]
  }

  depends_on = [module.cluster]
}

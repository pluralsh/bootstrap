variable "cluster_name" {
  type = string
}

variable "resource_group" {
  type = object({
    id       = string
    name     = string
    location = string
  })
}

variable "location" {
  description = "AKS must be in the subnet's region, which may differ from the resource group's location."
  type        = string
}

variable "subnet_id" {
  type = string
}

variable "include_network_metadata" {
  description = "Fetch the portal FQDN and full network profile for the management module's 9.x outputs."
  type        = bool
  default     = false
}

variable "node_resource_group" {
  type    = string
  default = null
}

variable "system_pool_vm_size" {
  type    = string
  default = null
}

variable "system_pool_labels" {
  type    = map(string)
  default = null
}

variable "kubernetes_version" {
  type = string
}

variable "orchestrator_version" {
  type = string
}

variable "workload_identity_enabled" {
  type = bool
}

variable "custom_ca_trust_certificates" {
  description = "Base64-encoded public CA certificates trusted on every node. Changing this list can reimage nodes."
  type        = list(string)
  default     = null
}

variable "container_insights_mode" {
  type    = string
  default = "auto"

  validation {
    condition     = contains(["auto", "managed", "external_rule", "disabled", "preserve"], var.container_insights_mode)
    error_message = "container_insights_mode must be auto, managed, external_rule, disabled or preserve."
  }

  validation {
    condition     = var.container_insights_mode != "preserve" || data.azapi_resource.existing.exists
    error_message = "Container Insights preservation requires an existing AKS cluster. Use managed for a new cluster."
  }
}

variable "node_pools" {
  description = "Pools keyed by their original name, with the Azure AKS 9.x node_pools options."
  nullable    = false
  type = map(object({
    vm_size                       = string
    orchestrator_version          = string
    node_count                    = optional(number)
    enable_auto_scaling           = optional(bool, false)
    min_count                     = optional(number)
    max_count                     = optional(number)
    create_before_destroy         = optional(bool, true)
    mode                          = optional(string, "User")
    node_labels                   = optional(map(string))
    node_taints                   = optional(list(string))
    tags                          = optional(map(string))
    zones                         = optional(set(string))
    os_type                       = optional(string, "Linux")
    os_disk_type                  = optional(string, "Managed")
    os_disk_size_gb               = optional(number)
    os_sku                        = optional(string)
    scale_down_mode               = optional(string, "Delete")
    priority                      = optional(string, "Regular")
    eviction_policy               = optional(string)
    spot_max_price                = optional(number)
    max_pods                      = optional(number)
    capacity_reservation_group_id = optional(string)
    custom_ca_trust_enabled       = optional(bool, false)
    enable_host_encryption        = optional(bool)
    enable_node_public_ip         = optional(bool)
    fips_enabled                  = optional(bool)
    gpu_instance                  = optional(string)
    host_group_id                 = optional(string)
    kubelet_disk_type             = optional(string)
    message_of_the_day            = optional(string)
    node_public_ip_prefix_id      = optional(string)
    pod_subnet_id                 = optional(string)
    proximity_placement_group_id  = optional(string)
    snapshot_id                   = optional(string)
    ultra_ssd_enabled             = optional(bool)
    workload_runtime              = optional(string)
    kubelet_config = optional(object({
      cpu_manager_policy        = optional(string)
      cpu_cfs_quota_enabled     = optional(bool)
      cpu_cfs_quota_period      = optional(string)
      image_gc_high_threshold   = optional(number)
      image_gc_low_threshold    = optional(number)
      topology_manager_policy   = optional(string)
      allowed_unsafe_sysctls    = optional(set(string))
      container_log_max_size_mb = optional(number)
      container_log_max_files   = optional(number)
      pod_max_pid               = optional(number)
    }))
    linux_os_config = optional(object({
      sysctl_config                 = optional(map(string))
      transparent_huge_page_enabled = optional(string)
      transparent_huge_page_defrag  = optional(string)
      swap_file_size_mb             = optional(number)
    }))
    node_network_profile = optional(object({
      node_public_ip_tags = optional(map(string))
    }))
    upgrade_settings = optional(object({
      drain_timeout_in_minutes      = optional(number)
      node_soak_duration_in_minutes = optional(number)
      max_surge                     = string
    }))
    windows_profile = optional(object({
      outbound_nat_enabled = optional(bool, true)
    }))
  }))

  validation {
    condition = alltrue([
      for pool in var.node_pools : try(length(trimspace(pool.vm_size)) > 0, false) && !can(regex("^Standard_DC[0-9]+s?_v2$", pool.vm_size))
    ])
    error_message = "Each pool needs a VM size compatible with Azure CNI Overlay. DCsv2 is unsupported."
  }

  validation {
    condition = alltrue([
      for pool in var.node_pools : pool.os_type == "Linux" &&
      !startswith(coalesce(pool.os_sku, "Linux"), "Windows") && pool.windows_profile == null
    ])
    error_message = "Azure CNI powered by Cilium supports Linux pools only. Remove Windows pool settings or use a cluster with a compatible network data plane."
  }

  validation {
    condition = alltrue([
      for pool in var.node_pools : alltrue([
        for count in [pool.node_count, pool.min_count, pool.max_count] :
        count == floor(count) && count >= (pool.mode == "System" ? 1 : 0) if count != null
      ])
    ])
    error_message = "Use whole node counts and bounds, starting at zero for user pools and one for system pools."
  }

  validation {
    condition = alltrue([
      for pool in var.node_pools : !pool.enable_auto_scaling || try(
        pool.max_count > 0 && pool.min_count <= coalesce(pool.node_count, pool.min_count) &&
        coalesce(pool.node_count, pool.min_count) <= pool.max_count, false
      )
    ])
    error_message = "Autoscaled pools require min_count and max_count, with node_count inside that range."
  }

  validation {
    condition     = alltrue([for pool in var.node_pools : !pool.custom_ca_trust_enabled])
    error_message = "AKS removed per-pool custom CA trust. Review the cluster-wide scope and reimaging impact, then use custom_ca_trust_certificates instead."
  }
}

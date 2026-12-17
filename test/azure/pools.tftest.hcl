mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { exists = false }
  }
}
mock_provider "azurerm" {}
mock_provider "random" {}

variables {
  cluster_name              = "plural"
  resource_group            = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural", name = "plural", location = "centralus" }
  location                  = "centralus"
  subnet_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/shared/subnets/aks"
  kubernetes_version        = "1.37"
  orchestrator_version      = "1.36"
  system_pool_vm_size       = "Standard_D4s_v3"
  workload_identity_enabled = true
  container_insights_mode   = "managed"
}

run "custom_pools" {
  command = plan
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  variables {
    node_pools = {
      spot = {
        vm_size               = "Standard_D4as_v5"
        orchestrator_version  = "1.36"
        priority              = "Spot"
        eviction_policy       = "Delete"
        spot_max_price        = -1
        zones                 = ["1", "3"]
        create_before_destroy = false
        enable_auto_scaling   = true
        min_count             = 0
        max_count             = 6
        node_count            = 0
        node_labels           = { "kubernetes.azure.com/scalesetpriority" = "spot" }
        node_taints           = ["kubernetes.azure.com/scalesetpriority=spot:NoSchedule"]
      }
      workers = {
        vm_size              = "Standard_D4s_v3"
        orchestrator_version = "1.36"
        node_count           = 5
        max_pods             = 60
        os_disk_size_gb      = 90
        kubelet_config       = { cpu_cfs_quota_enabled = true, pod_max_pid = 512 }
        linux_os_config = {
          sysctl_config = {
            net_ipv4_tcp_keepalive_intvl     = 10
            net_ipv4_ip_local_port_range_min = 30000
            net_ipv4_ip_local_port_range_max = 60999
          }
        }
        upgrade_settings = {
          drain_timeout_in_minutes      = 40
          max_surge                     = "25%"
          node_soak_duration_in_minutes = 2
        }
      }
    }
  }
  assert {
    condition = (
      azapi_resource.fixed_pool["spot"].name == "spot" &&
      azapi_resource.fixed_pool["spot"].body.properties.count == 0 &&
      azapi_resource.fixed_pool["spot"].body.properties.scaleSetPriority == "Spot" &&
      azapi_resource.fixed_pool["spot"].body.properties.maxCount == 6 &&
      contains(local.pools.spot.ignored_paths, "properties.count") &&
      length(azapi_resource.fixed_pool["spot"].body.properties.availabilityZones) == 2 &&
      azapi_resource.fixed_pool["spot"].body.properties.vnetSubnetID == var.subnet_id
    )
    error_message = "Fixed-name Spot pools must keep their zones, subnet and scale-to-zero behavior."
  }
  assert {
    condition = (
      azapi_resource.rotating_pool["workers"].body.properties.count == 5 &&
      local.pools.workers.ignored_paths == null &&
      azapi_resource.rotating_pool["workers"].body.properties.kubeletConfig.podMaxPids == 512 &&
      azapi_resource.rotating_pool["workers"].body.properties.linuxOSConfig.sysctls.netIpv4IpLocalPortRange == "30000 60999" &&
      azapi_resource.rotating_pool["workers"].body.properties.upgradeSettings.drainTimeoutInMinutes == 40
    )
    error_message = "Fixed-size pools must keep their count and typed kubelet, Linux and upgrade settings."
  }
}

run "invalid_bounds" {
  command = plan
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  variables {
    node_pools = {
      apps = {
        vm_size              = "Standard_D2s_v3"
        orchestrator_version = "1.36"
        enable_auto_scaling  = true
        node_count           = 7
        min_count            = 1
        max_count            = 5
      }
    }
  }
  expect_failures = [var.node_pools]
}

run "retired_per_pool_trust" {
  command = plan
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  variables {
    node_pools = {
      apps = {
        vm_size                 = "Standard_D2s_v3"
        orchestrator_version    = "1.36"
        custom_ca_trust_enabled = true
      }
    }
  }
  expect_failures = [var.node_pools]
}

run "windows_with_cilium" {
  command = plan
  module {
    source = "../../terraform/modules/clusters/azure/aks"
  }
  variables {
    node_pools = {
      win = {
        vm_size               = "Standard_D4s_v3"
        orchestrator_version  = "1.36"
        os_type               = "Windows"
        create_before_destroy = false
      }
    }
  }
  expect_failures = [var.node_pools]
}

mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { exists = false }
  }
}
mock_provider "random" {}
mock_provider "azurerm" {
  mock_resource "azurerm_subnet" {
    override_during = plan
    defaults        = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/shared/subnets/aks" }
  }
  mock_data "azurerm_resource_group" {
    defaults = {
      id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural"
      location = "centralus"
    }
  }
  mock_data "azurerm_subscription" {
    defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000" }
  }
  mock_data "azurerm_client_config" {
    defaults = { subscription_id = "00000000-0000-0000-0000-000000000000" }
  }
}
mock_provider "time" {}

run "management_defaults" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  assert {
    condition = (
      keys(local.full_node_pools) == ["green"] &&
      local.full_node_pools.green.node_labels[local.runner_label] == "true" &&
      length(local.full_node_pools.green.node_taints) == 0 &&
      local.full_node_pools.green.orchestrator_version == var.kubernetes_version
    )
    error_message = "The active pool must run management stack jobs."
  }
  assert {
    condition = (
      azapi_update_resource.devbox_nap[0].body.properties.nodeProvisioningProfile.mode == "Auto" &&
      azapi_update_resource.devbox_nap[0].body.properties.nodeProvisioningProfile.defaultNodePools == "None" &&
      length(azurerm_federated_identity_credential.stacks) == 1 &&
      length(azurerm_federated_identity_credential.devbox) == 2
    )
    error_message = "Devbox NAP must coexist with the autoscaler and both devbox service accounts."
  }
  assert {
    condition = (
      azurerm_subnet.network.private_endpoint_network_policies == "Disabled" &&
      azurerm_subnet.postgres.private_endpoint_network_policies == "Enabled"
    )
    error_message = "The AzureRM upgrade must preserve the two original subnet policies."
  }
}

run "blue_to_green" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  variables {
    kubernetes_version      = "1.36"
    next_kubernetes_version = "1.37"
    node_pools = {
      blue = {
        vm_size     = "Standard_D4s_v3"
        node_labels = { team = "core", "platform.plural.sh/stack-runner" = "true" }
        node_taints = ["dedicated=core:PreferNoSchedule"]
      }
      green = { vm_size = "Standard_D4s_v3" }
      apps  = { vm_size = "Standard_D2s_v3", node_count = 2 }
    }
  }
  assert {
    condition = (
      local.full_node_pools.blue.orchestrator_version == "1.36" &&
      local.full_node_pools.apps.orchestrator_version == "1.36" &&
      local.full_node_pools.green.orchestrator_version == "1.37" &&
      local.full_node_pools.green.node_labels[local.runner_label] == "true" &&
      !contains(keys(local.full_node_pools.blue.node_labels), local.runner_label) &&
      local.full_node_pools.blue.node_labels.team == "core" &&
      contains(local.full_node_pools.blue.node_taints, local.drain_taint) &&
      contains(local.full_node_pools.blue.node_taints, "dedicated=core:PreferNoSchedule")
    )
    error_message = "Only the new pool should advance and receive runner jobs. Preserve custom labels and taints."
  }
}

run "green_to_blue" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  variables {
    kubernetes_version      = "1.35"
    next_kubernetes_version = "1.36"
  }
  assert {
    condition = (
      local.full_node_pools.green.orchestrator_version == "1.35" &&
      contains(local.full_node_pools.green.node_taints, local.drain_taint) &&
      local.full_node_pools.blue.orchestrator_version == "1.36" &&
      local.full_node_pools.blue.node_labels[local.runner_label] == "true"
    )
    error_message = "An even target minor must hand runner jobs to blue."
  }
}

run "finish_upgrade" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  variables {
    kubernetes_version      = "1.36"
    next_kubernetes_version = "1.36"
    create_resource_group   = true
    system_pool_vm_size     = "Standard_D4s_v3"
    create_db               = false
  }
  assert {
    condition = (
      keys(local.full_node_pools) == ["blue"] &&
      local.full_node_pools.blue.orchestrator_version == "1.36" &&
      local.full_node_pools.blue.node_labels[local.runner_label] == "true" &&
      length(local.full_node_pools.blue.node_taints) == 0
    )
    error_message = "The nodes stage should keep only the new pool."
  }
}

run "patch_upgrade" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  variables {
    kubernetes_version      = "1.36.1"
    next_kubernetes_version = "1.36.2"
  }
  assert {
    condition = (
      keys(local.full_node_pools) == ["blue"] &&
      local.full_node_pools.blue.orchestrator_version == "1.36.1" &&
      local.has_runner_pool &&
      length(local.full_node_pools.blue.node_taints) == 0
    )
    error_message = "A patch upgrade must leave the runner schedulable on the current nodes."
  }
}

run "minimal_management" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  variables {
    node_pools                = {}
    devbox_enabled            = false
    workload_identity_enabled = false
    create_db                 = false
  }
  assert {
    condition = (
      !local.has_runner_pool &&
      length(azapi_update_resource.devbox_nap) == 0 &&
      length(azapi_resource_action.devbox_nap_feature) == 0 &&
      length(azurerm_federated_identity_credential.devbox) == 0 &&
      length(azurerm_federated_identity_credential.stacks) == 0
    )
    error_message = "Disabled features must not register NAP or create federation with a missing issuer."
  }
}

run "devbox_requires_identity" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  variables {
    workload_identity_enabled = false
  }
  expect_failures = [var.devbox_enabled]
}

run "legacy_monitoring_transition" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  variables {
    container_insights_mode = "disabled"
  }
}

run "single_colour" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  variables {
    kubernetes_version      = "1.36"
    next_kubernetes_version = "1.37"
    node_pools = {
      green = {
        vm_size     = "Standard_D4s_v3"
        node_labels = { team = "core" }
        node_taints = ["dedicated=core:NoSchedule"]
      }
    }
  }
  assert {
    condition = (
      keys(local.full_node_pools) == ["green"] &&
      local.full_node_pools.green.orchestrator_version == "1.36" &&
      local.full_node_pools.green.node_labels.team == "core" &&
      local.full_node_pools.green.node_labels[local.runner_label] == "true" &&
      length(local.full_node_pools.green.node_taints) == 1 &&
      contains(local.full_node_pools.green.node_taints, "dedicated=core:NoSchedule") &&
      !local.has_runner_pool
    )
    error_message = "Keep the single configured colour and provide a runner fallback for its custom taint."
  }
}

run "invalid_upgrade_target" {
  command = plan
  module {
    source = "../../terraform/clouds/azure"
  }
  variables {
    next_kubernetes_version = "latest"
  }
  expect_failures = [var.next_kubernetes_version]
}

# Terraform can only expect a failure in the root under test. Seed the
# surviving keeper from each 9.2.0 fixture and run the shared AKS module directly.
mock_provider "null" {}
mock_provider "random" {}
mock_provider "azurerm" { source = "./mocks" }
mock_provider "azapi" {
  mock_data "azapi_resource" {
    defaults = { exists = false, output = {} }
  }
}

variables {
  cluster_name = "plural"
  resource_group = {
    id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural"
    name     = "plural"
    location = "centralus"
  }
  location                  = "centralus"
  subnet_id                 = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn"
  kubernetes_version        = "1.37"
  orchestrator_version      = "1.37"
  workload_identity_enabled = true
  node_pools                = {}
}

run "keeper_mgmt" {
  state_key = "mgmt"
  command   = apply
  module { source = "./fixtures/mgmt/cluster/aks" }
  plan_options {
    target = [null_resource.kubernetes_cluster_name_keeper]
  }
}

run "migrated_mgmt" {
  state_key = "mgmt"
  command   = apply
  module { source = "../../../terraform/modules/clusters/azure/aks" }
  plan_options {
    target = [null_resource.kubernetes_cluster_name_keeper, terraform_data.container_insights]
  }
  override_data {
    target = data.azapi_resource.existing
    values = { exists = true }
  }
  assert {
    condition     = terraform_data.container_insights[0].triggers_replace.name == var.cluster_name
    error_message = "The monitoring record must come from the mgmt migration."
  }
}

run "missing_mgmt" {
  state_key = "mgmt"
  command   = plan
  module { source = "../../../terraform/modules/clusters/azure/aks" }
  expect_failures = [terraform_data.container_insights]
}

run "keeper_workload" {
  state_key = "workload"
  command   = apply
  module { source = "./fixtures/workload/aks" }
  plan_options {
    target = [null_resource.kubernetes_cluster_name_keeper]
  }
}

run "migrated_workload" {
  state_key = "workload"
  command   = apply
  module { source = "../../../terraform/modules/clusters/azure/aks" }
  plan_options {
    target = [null_resource.kubernetes_cluster_name_keeper, terraform_data.container_insights]
  }
  override_data {
    target = data.azapi_resource.existing
    values = { exists = true }
  }
  assert {
    condition     = terraform_data.container_insights[0].triggers_replace.name == var.cluster_name
    error_message = "The monitoring record must come from the workload migration."
  }
}

run "missing_workload" {
  state_key = "workload"
  command   = plan
  module { source = "../../../terraform/modules/clusters/azure/aks" }
  expect_failures = [terraform_data.container_insights]
}

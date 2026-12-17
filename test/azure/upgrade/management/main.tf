# Keep the module path used by the cloud installation's terraform/mgmt root.
module "mgmt" {
  source                  = "../../../../terraform/clouds/azure"
  cluster_name            = "plural"
  resource_group_name     = "plural"
  location                = "centralus"
  create_db               = false
  container_insights_mode = "disabled"
}

terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm" }
    azapi   = { source = "Azure/azapi" }
    time    = { source = "hashicorp/time" }
    random  = { source = "hashicorp/random" }
  }
}

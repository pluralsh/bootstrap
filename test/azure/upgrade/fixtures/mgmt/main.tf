terraform {
  required_providers {
    azurerm = { source = "hashicorp/azurerm" }
    azapi   = { source = "Azure/azapi" }
    random  = { source = "hashicorp/random" }
  }
}

module "mgmt" { source = "./cluster" }

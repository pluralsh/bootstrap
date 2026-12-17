# This root only runs mock tests. Each run selects the module being tested.
terraform {
  required_version = ">= 1.11, < 2.0"

  required_providers {
    azapi = {
      source = "Azure/azapi"
    }
    azurerm = {
      source = "hashicorp/azurerm"
    }
    null = {
      source = "hashicorp/null"
    }
    plural = {
      source = "pluralsh/plural"
    }
    random = {
      source = "hashicorp/random"
    }
    time = {
      source = "hashicorp/time"
    }
  }
}

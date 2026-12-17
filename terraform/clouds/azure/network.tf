resource "azurerm_virtual_network" "network" {
  address_space       = var.network_cidrs
  location            = local.resource_group.location
  name                = local.network_name
  resource_group_name = local.resource_group.name
}

resource "azurerm_subnet" "network" {
  address_prefixes     = var.subnet_cidrs
  name                 = "${local.network_name}-sn"
  resource_group_name  = local.resource_group.name
  virtual_network_name = azurerm_virtual_network.network.name
  # AzureRM 3.x inverted the old enforce_private_link_endpoint_network_policies flag.
  private_endpoint_network_policies = "Disabled"
}

resource "azurerm_subnet" "postgres" {
  name                 = "${local.network_name}-pg"
  resource_group_name  = local.resource_group.name
  virtual_network_name = azurerm_virtual_network.network.name
  address_prefixes     = var.postgres_cidrs
  # Preserve the 3.x default on the delegated subnet.
  private_endpoint_network_policies = "Enabled"
  service_endpoints                 = ["Microsoft.Storage"]
  delegation {
    name = "fs"
    service_delegation {
      name = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = [
        "Microsoft.Network/virtualNetworks/subnets/join/action",
      ]
    }
  }
}

output "cluster" {
  value     = module.aks.cluster
  sensitive = true
}

output "network" {
  value = azurerm_virtual_network.network
}

output "db" {
  value     = azurerm_postgresql_flexible_server.postgres
  sensitive = true
}

output "db_url" {
  value     = local.db_url
  sensitive = true
}

output "ready" {
  value      = module.aks.cluster
  sensitive  = true
  depends_on = [module.aks]
}

output "identity" {
  value = azurerm_user_assigned_identity.stacks.client_id
}

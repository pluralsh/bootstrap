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
mock_resource "azurerm_kubernetes_cluster" {
  defaults = {
    id                  = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ContainerService/managedClusters/plural"
    node_resource_group = "MC_plural_plural_centralus"
    identity            = { type = "SystemAssigned", principal_id = "00000000-0000-0000-0000-000000000003" }
    oidc_issuer_url     = "https://issuer.invalid/"
    kubelet_identity    = [{ object_id = "00000000-0000-0000-0000-000000000001" }]
    kube_config         = [{ host = "https://test.invalid", cluster_ca_certificate = "Y2E=", client_key = "bW9jaw==", client_certificate = "Y2VydA==" }]
  }
}
mock_resource "azurerm_log_analytics_workspace" {
  defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.OperationalInsights/workspaces/plural-workspace" }
}
mock_resource "azurerm_subnet" {
  defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn" }
}
mock_resource "azurerm_user_assigned_identity" {
  defaults = {
    id           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.ManagedIdentity/userAssignedIdentities/test"
    principal_id = "00000000-0000-0000-0000-000000000002"
  }
}
mock_resource "azurerm_virtual_network" {
  defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network" }
}
mock_resource "azurerm_storage_account" {
  defaults = { id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Storage/storageAccounts/atepluraltest1234" }
}

mock_data "azurerm_kubernetes_cluster" {
  defaults = {
    fqdn                = "test.invalid"
    identity            = [{ type = "SystemAssigned", principal_id = "00000000-0000-0000-0000-000000000003" }]
    node_resource_group = "MC_plural_plural_centralus"
    oidc_issuer_url     = "https://issuer.invalid/"
    kubelet_identity    = [{ object_id = "00000000-0000-0000-0000-000000000001" }]
    kube_config         = [{ host = "https://test.invalid", cluster_ca_certificate = "Y2E=", client_key = "bW9jaw==", client_certificate = "Y2VydA==" }]
    oms_agent           = [{ msi_auth_for_monitoring_enabled = false }]
  }
}

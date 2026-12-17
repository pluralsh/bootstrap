resource "azurerm_role_assignment" "aks-network-identity-kubelet" {
  scope                = azurerm_virtual_network.network.id
  role_definition_name = "Network Contributor"
  principal_id         = module.aks.kubelet_identity[0].object_id

  depends_on = [module.aks, azurerm_virtual_network.network]
}

resource "azurerm_role_assignment" "aks-network-identity-ssi" {
  scope                = azurerm_virtual_network.network.id
  role_definition_name = "Network Contributor"
  principal_id         = module.aks.principal_id

  depends_on = [module.aks, azurerm_virtual_network.network]
}

resource "azurerm_user_assigned_identity" "stacks" {
  resource_group_name = local.resource_group.name
  location            = local.resource_group.location

  name = "${var.cluster_name}-plrl-stacks"
}

resource "azurerm_role_assignment" "stacks-ssi" {
  scope                = local.rg.id
  role_definition_name = "Owner"
  principal_id         = azurerm_user_assigned_identity.stacks.principal_id
}

data "azurerm_subscription" "current" {}

# Stacks also grant roles outside the resource group, e.g. the cloud functions get custom roles
# on the AKS node resource groups (MC_...), which every cluster adds. Like the AWS and GCP stack
# roles, this lets them define and assign roles anywhere in the subscription.
resource "azurerm_role_assignment" "stacks-uaa" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "User Access Administrator"
  principal_id         = azurerm_user_assigned_identity.stacks.principal_id
}

resource "azurerm_federated_identity_credential" "stacks" {
  count                     = var.workload_identity_enabled ? 1 : 0
  name                      = "${var.cluster_name}-stacks"
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = module.aks.oidc_issuer_url
  user_assigned_identity_id = azurerm_user_assigned_identity.stacks.id
  subject                   = "system:serviceaccount:plrl-deploy-operator:stacks"
}

# The 3.x mock cannot populate the optional kubelet block. Supply the same
# synthetic principal returned by the AKS lookup in the migration plan.
resource "azurerm_role_assignment" "aks-network-identity-kubelet" {
  principal_id = "00000000-0000-0000-0000-000000000001"
}

# AVM's credential actions run at creation. Read the current user credentials
# on refresh as well, so certificate rotation doesn't break existing providers.
data "azurerm_kubernetes_cluster" "current" {
  # The ID is unknown until creation but stable across upgrades. Depending on
  # the whole module here would invalidate kubelet IAM on every version change.
  name                = basename(module.cluster.resource_id)
  resource_group_name = var.resource_group.name
}

locals {
  current = data.azurerm_kubernetes_cluster.current
  user    = local.current.kube_config[0]
  admin   = try(local.current.kube_admin_config[0], null)

  # AVM recomputes its outputs on any update. Keep the existing provider host
  # and federation stable, even while the control plane is being upgraded.
  issuer = try(coalesce(local.current.oidc_issuer_url, module.cluster.oidc_issuer_profile_issuer_url), null)
}

# Keep the identifiers used by IAM and NAP separate from the sensitive connection data.
output "aks_id" {
  value = module.cluster.resource_id
}

output "principal_id" {
  # A state move can leave the AzAPI identity unset until refresh. Use the
  # existing system identity for the network role assignment in that plan.
  value = try(local.current.identity[0].principal_id, module.cluster.identity_principal_id)
}

output "kubelet_identity" {
  value = local.current.kubelet_identity
}

output "oidc_issuer_url" {
  value = local.issuer
}

# Management exposed the complete 9.x output object as both cluster and ready.
# Keep that interface for generated repositories, including base64 certificates.
output "cluster" {
  sensitive = true

  # Conditions on the data sources can defer their reads until apply. Keep
  # preflight checks here so providers can still connect during planning.
  precondition {
    condition     = !data.azapi_resource.existing.exists || can(regex(".+", local.existing.system_vm_size))
    error_message = "The existing cluster has no identifiable nodepool system pool. Review the pool layout before migrating."
  }

  precondition {
    condition = !data.azapi_resource.existing.exists || try(
      lower(data.azapi_resource.existing.location) == lower(replace(var.location, " ", "")) &&
      lower(local.existing.system_subnet_id) == lower(var.subnet_id), false
    )
    error_message = "The existing AKS region or system pool subnet differs from the requested network. Check the stack's network context and subnet before migrating."
  }

  precondition {
    condition     = !data.azapi_resource.existing.exists || var.system_pool_vm_size == null || try(lower(local.existing.system_vm_size) == lower(var.system_pool_vm_size), false)
    error_message = "Omit system_pool_vm_size or match the existing nodepool. Rotate the system pool separately from the module migration."
  }

  precondition {
    condition     = var.container_insights_mode == "disabled" || alltrue([for agent in local.current.oms_agent : agent.msi_auth_for_monitoring_enabled])
    error_message = "Container Insights still uses certificate authentication. Migrate with container_insights_mode = \"disabled\" first, then enable managed identity in a separate run."
  }

  value = {
    aks_id               = module.cluster.resource_id
    aks_name             = module.cluster.name
    location             = var.location
    node_resource_group  = local.current.node_resource_group
    cluster_fqdn         = local.current.fqdn
    cluster_private_fqdn = local.current.private_fqdn
    cluster_portal_fqdn  = try(data.azapi_resource.metadata.output.properties.azurePortalFQDN, "")
    cluster_identity     = try(local.current.identity[0], null)
    kubelet_identity     = local.current.kubelet_identity
    oidc_issuer_url      = local.issuer
    network_profile      = local.network_profile

    host                         = local.user.host
    client_certificate           = local.user.client_certificate
    client_key                   = local.user.client_key
    cluster_ca_certificate       = local.user.cluster_ca_certificate
    username                     = local.user.username
    password                     = local.user.password
    kube_config_raw              = local.current.kube_config_raw
    kube_admin_config_raw        = local.current.kube_admin_config_raw
    admin_host                   = try(local.admin.host, "")
    admin_client_certificate     = try(local.admin.client_certificate, "")
    admin_client_key             = try(local.admin.client_key, "")
    admin_cluster_ca_certificate = try(local.admin.cluster_ca_certificate, "")
    admin_username               = try(local.admin.username, "")
    admin_password               = try(local.admin.password, "")

    azurerm_log_analytics_workspace_id                 = azurerm_log_analytics_workspace.main.id
    azurerm_log_analytics_workspace_name               = azurerm_log_analytics_workspace.main.name
    azurerm_log_analytics_workspace_primary_shared_key = azurerm_log_analytics_workspace.main.primary_shared_key
    oms_agent                                          = var.container_insights_mode == "disabled" ? null : try(local.current.oms_agent[0], null)
    oms_agent_enabled                                  = var.container_insights_mode != "disabled"

    aci_connector_linux                 = try(local.current.aci_connector_linux[0], null)
    aci_connector_linux_enabled         = can(local.current.aci_connector_linux[0])
    azure_policy_enabled                = local.current.azure_policy_enabled
    http_application_routing_zone_name  = local.current.http_application_routing_zone_name != null ? local.current.http_application_routing_zone_name : ""
    ingress_application_gateway         = try(local.current.ingress_application_gateway[0], null)
    ingress_application_gateway_enabled = can(local.current.ingress_application_gateway[0])
    key_vault_secrets_provider          = try(local.current.key_vault_secrets_provider[0], null)
    key_vault_secrets_provider_enabled  = can(local.current.key_vault_secrets_provider[0])
    open_service_mesh_enabled           = local.current.open_service_mesh_enabled

    # Bootstrap has never configured an SSH profile or web app routing.
    generated_cluster_private_ssh_key = null
    generated_cluster_public_ssh_key  = null
    web_app_routing_identity          = []
  }
}

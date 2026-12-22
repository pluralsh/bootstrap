locals {
  identity = jsondecode(data.plural_service_context.identity.configuration)
  network  = jsondecode(data.plural_service_context.network.configuration)

  # The control plane can advance independently. All pools follow kubernetes_version.
  next_kubernetes_version = coalesce(var.next_kubernetes_version, var.kubernetes_version)
}

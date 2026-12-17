# AzureRM's cluster data source only returns part of the old network profile.
# AVM's export filter also omits azurePortalFQDN. Limit the extra GET to those
# two properties so downstream management consumers keep the 9.x interface.
data "azapi_resource" "metadata" {
  count = var.include_network_metadata ? 1 : 0

  type                   = local.cluster_type
  resource_id            = module.cluster.resource_id
  response_export_values = ["properties.azurePortalFQDN", "properties.networkProfile"]
}

locals {
  metadata = one(data.azapi_resource.metadata[*].output)
  network  = try(local.metadata.properties.networkProfile, null)
  lb       = try(local.network.loadBalancerProfile, null)
  nat      = try(local.network.natGatewayProfile, null)

  network_profile = tolist([
    for profile in local.current.network_profile : merge(profile, {
      ebpf_data_plane         = try(local.network.networkDataplane, "")
      network_data_plane      = try(local.network.networkDataplane, "")
      network_mode            = try(local.network.networkMode, "")
      network_plugin_mode     = try(lower(local.network.networkPluginMode), "")
      load_balancer_sku       = try(lower(profile.load_balancer_sku), "")
      ip_versions             = try(tolist(local.network.ipFamilies), [])
      pod_cidrs               = try(tolist(local.network.podCidrs), [])
      service_cidrs           = try(tolist(local.network.serviceCidrs), [])
      outbound_ip_address_ids = toset([])
      outbound_ip_prefix_ids  = toset([])
      load_balancer_profile = local.lb == null ? [] : [{
        effective_outbound_ips      = toset(try(local.lb.effectiveOutboundIPs[*].id, []))
        idle_timeout_in_minutes     = try(local.lb.idleTimeoutInMinutes, 0)
        managed_outbound_ip_count   = try(local.lb.managedOutboundIPs.count, 0)
        managed_outbound_ipv6_count = try(local.lb.managedOutboundIPs.countIPv6, 0)
        outbound_ip_address_ids     = toset(try(local.lb.outboundIPs.publicIPs[*].id, []))
        outbound_ip_prefix_ids      = toset(try(local.lb.outboundIPPrefixes.publicIPPrefixes[*].id, []))
        outbound_ports_allocated    = try(local.lb.allocatedOutboundPorts, 0)
      }]
      nat_gateway_profile = local.nat == null ? [] : [{
        effective_outbound_ips    = toset(try(local.nat.effectiveOutboundIPs[*].id, []))
        idle_timeout_in_minutes   = try(local.nat.idleTimeoutInMinutes, 0)
        managed_outbound_ip_count = try(local.nat.managedOutboundIPProfile.count, 0)
      }]
    })
  ])
}

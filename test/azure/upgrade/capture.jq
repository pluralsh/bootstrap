# The test event also contains computed credentials. Only copy explicitly
# selected fields from Azure resources, the storage name generator and the AKS name keeper.
def resources: .resources[]?, (.child_modules[]? | resources);
def name_keeper: test("^(module[.]mgmt[.])?module[.]aks[.]null_resource[.]kubernetes_cluster_name_keeper$");
def args:
  .type as $type | .index as $key | .values |
  if $type == "azurerm_kubernetes_cluster" then
    {name, location, resource_group_name, dns_prefix, kubernetes_version, sku_tier,
     oidc_issuer_enabled, workload_identity_enabled,
     default_node_pool: [.default_node_pool[0] | {name, vm_size, node_count, orchestrator_version, os_disk_size_gb, vnet_subnet_id}],
     network_profile: [.network_profile[0] | {network_plugin, network_plugin_mode, network_data_plane: .ebpf_data_plane}],
     identity: [.identity[0] | {type}],
     storage_profile: [.storage_profile[] | {disk_driver_enabled, file_driver_enabled, snapshot_controller_enabled}],
     oms_agent: [.oms_agent[] | {log_analytics_workspace_id, msi_auth_for_monitoring_enabled}]}
  elif $type == "azurerm_kubernetes_cluster_node_pool" then
    # The 9.x module uses a random four-hex suffix. Stabilize it only after
    # checking the actual naming convention.
    if (.name | test("^" + $key + "[a-f0-9]{4}$") | not) then error("unexpected pool name") else
    {name: ($key + "abcd"), kubernetes_cluster_id, vm_size, node_count, orchestrator_version,
     auto_scaling_enabled: .enable_auto_scaling, min_count, max_count, vnet_subnet_id, node_labels, node_taints} end
  elif $type == "azurerm_log_analytics_workspace" then
    {name, location, resource_group_name, sku, retention_in_days}
  elif $type == "azurerm_log_analytics_solution" then
    {solution_name, location, resource_group_name, workspace_name, workspace_resource_id, plan: [.plan[] | {publisher, product}]}
  elif $type == "azurerm_federated_identity_credential" then
    {name, audience, issuer, subject, user_assigned_identity_id: .parent_id}
  elif $type == "azurerm_role_assignment" then
    {scope, role_definition_name, principal_id}
  elif $type == "azurerm_user_assigned_identity" then
    {name, location, resource_group_name}
  elif $type == "azurerm_virtual_network" then
    {name, location, resource_group_name, address_space}
  elif $type == "azurerm_subnet" then
    {name, resource_group_name, virtual_network_name, address_prefixes, service_endpoints,
     private_endpoint_network_policies: (if .enforce_private_link_endpoint_network_policies then "Disabled" else "Enabled" end),
     delegation: [.delegation[] | {name, service_delegation: [.service_delegation[] | {name, actions}]}]}
  elif $type == "azurerm_private_dns_zone" then
    {name, resource_group_name}
  elif $type == "azurerm_private_dns_zone_virtual_network_link" then
    {name, resource_group_name, private_dns_zone_name, virtual_network_id}
  elif $type == "random_string" then
    {length, upper, special}
  elif $type == "null_resource" then
    {triggers: {name: (.triggers.name // error("missing AKS name keeper trigger"))}}
  elif $type == "azurerm_storage_account" then
    {name, location, resource_group_name, account_tier, account_replication_type, min_tls_version, allow_nested_items_to_be_public}
  elif $type == "azurerm_storage_container" then
    {name, storage_account_name, container_access_type}
  elif $type == "azapi_resource_action" then
    {type, resource_id, action, method, response_export_values}
  elif $type == "azapi_update_resource" then
    {type, resource_id, body: (.body | if type == "string" then fromjson else . end)}
  else error("unhandled Azure resource: " + $type) end;

if .type == "test_state" then
  [.test_state.root_module | resources |
    select(.mode == "managed" and ((.type | test("^(azurerm|azapi)_")) or
      (.type == "random_string" and .name == "devbox") or (.address | name_keeper))) |
    {key: .address, value: args}] | from_entries |
  if ([keys[] | select(name_keeper)] | length) == 1 then .
  else error("expected one AKS 9.2.0 cluster name keeper") end
elif .type == "diagnostic" and .diagnostic.severity == "error" then
  error(.diagnostic.summary | split("\n")[0])
else empty end

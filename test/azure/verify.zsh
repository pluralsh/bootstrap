#!/bin/zsh
# Terraform assertions cannot see resources inside a child module. Inspect the
# rendered AVM requests as well, without printing the plan or any credentials.
set -euo pipefail
cd "${0:A:h}"

terraform test -json -verbose | jq -ner '
  def check($ok; $message):
    if $ok then . else error(.["@testrun"] + " - " + $message) end;

  # Runs with expect_failures can emit partial plans and error diagnostics.
  # Terraform verifies their exact failure source and reports unexpected failures.
  def negative:
    .["@testrun"] as $run |
    ["devbox_requires_identity", "invalid_upgrade_target", "invalid_bounds", "windows_with_cilium",
     "retired_per_pool_trust", "prevent_system_resize", "prevent_subnet_change", "prevent_legacy_auth_upgrade",
     "prevent_preserve_on_new_cluster"] |
    index($run) != null;

  def verify:
    .["@testrun"] as $run |
    ($run == "legacy_monitoring_transition" or $run == "disable_legacy_monitoring") as $disabled |
    .test_plan.resource_changes as $changes |
    ([$changes[] | select(.type == "azapi_resource" and .name == "this")][0].change.after) as $aks |
    $aks.body.properties as $p |
    $p.agentPoolProfiles[0] as $system |
    ([$changes[] | select(.type == "azurerm_monitor_data_collection_rule")][0].change.after) as $rule |
    ([$changes[] | select(.type == "azurerm_log_analytics_workspace")][0].change.after) as $workspace |
    [$changes[] | select(.type == "azapi_resource" and (.name | endswith("_pool"))) | .change.after.body.properties] as $pools |
    check($aks.body.sku.tier == "Standard" and $p.enableRBAC and $p.disableLocalAccounts == false and
          $aks.identity[0].type == "SystemAssigned" and $p.dnsPrefix == $aks.name; "AKS access or SKU") |
    check($p.networkProfile.networkPlugin == "azure" and $p.networkProfile.networkPluginMode == "overlay" and
          $p.networkProfile.networkDataplane == "cilium" and $p.networkProfile.networkPolicy == "cilium"; "network") |
    check($system.name == "nodepool" and $system.count == 2 and $system.osDiskSizeGB == 60 and
          $system.osDiskType == "Managed" and $system.mode == "System" and
          $system.vnetSubnetID != null and all($pools[]; .vnetSubnetID == $system.vnetSubnetID); "system pool or subnet") |
    check($p.storageProfile.diskCSIDriver.enabled and $p.storageProfile.fileCSIDriver.enabled and
          $p.storageProfile.snapshotController.enabled; "storage") |
    check($aks.timeouts.update == "90m" and
          all($changes[] | select(.type == "azapi_resource" and (.name | endswith("_pool"))); .change.after.timeouts.update == "60m"); "operation timeouts") |
    (if ($disabled | not) and $run != "workload_nodes" and $run != "preserve_absent_monitoring" then
      check($rule.location == $workspace.location and
            $rule.data_flow[0].streams == ["Microsoft-ContainerInsights-Group-Default"] and
            $rule.data_sources[0].extension[0].extension_name == "ContainerInsights" and
            any($changes[]; .type == "azurerm_monitor_data_collection_rule_association"); "monitoring rule and association")
    else . end) |
    (if $run == "preserve_absent_monitoring" then
      check($p.addonProfiles.omsagent == null and
            all($changes[]; (.type | startswith("azurerm_monitor_data_collection_rule")) | not); "absent monitoring was enabled")
    elif $disabled then
      check($p.addonProfiles.omsagent.enabled == false and
            any($changes[]; .type == "azurerm_log_analytics_workspace") and
            any($changes[]; .type == "azurerm_log_analytics_solution") and
            all($changes[]; (.type | startswith("azurerm_monitor_data_collection_rule")) | not); "monitoring transition")
    else
      check($p.addonProfiles.omsagent.enabled and $p.addonProfiles.omsagent.config.useAADAuth == "true"; "monitoring")
    end) |
    check(($p.oidcIssuerProfile.enabled // false) == $p.securityProfile.workloadIdentity.enabled; "OIDC and workload identity") |
    check(any($changes[]; .type == "azapi_update_resource" and .name == "default_agent_pool" and
              .change.after.body.properties.orchestratorVersion == $system.orchestratorVersion); "system pool update") |
    if $run == "migrate" or $run == "disable_legacy_monitoring" then
      check($p.nodeResourceGroup == "MC_custom" and $system.vmSize == "Standard_D2s_v3"; "preserve the existing node group and VM size") |
      check($p.kubernetesVersion == "1.37" and $system.orchestratorVersion == "1.36" and
            ($pools | length) == 2; "preserve the control plane and system versions and both custom pools") |
      check(([$changes[] | select(.previous_address != null)] | length) == 5 and
            any($changes[]; .address == "azapi_update_resource.aks_cluster_post_create" and .change.actions == ["forget"]) and
            all($changes[]; (.change.actions | index("delete")) == null); "expected five moves and no deletes")
    elif $run == "management_defaults" or $run == "workload_defaults" then
      check(any($changes[]; .mode == "data" and .type == "azapi_resource" and .name == "metadata") ==
            ($run == "management_defaults"); "only management needs the legacy portal and network lookup") |
      check($system.vmSize == "Standard_D4s_v3" and ($pools | length) == 1 and
            ($pools[0] | .count == 3 and .enableAutoScaling and .minCount == 1 and .maxCount == 20); "system size or autoscaling defaults")
    elif $run == "workload_control_plane" then
      check($aks.location == "eastus" and $system.vmSize == "Standard_D4s_v3" and
            $p.kubernetesVersion == "1.37" and $system.orchestratorVersion == "1.36" and
            ($pools | length) == 2 and all($pools[]; .orchestratorVersion == "1.36"); "control plane must advance alone")
    elif $run == "older_network_context" then
      check($aks.location == "westus" and $p.nodeResourceGroup == "MC_custom" and
            $p.securityProfile.customCATrustCertificates == [("sample public CA" | @base64)] and
            ($pools | length) == 0; "legacy network context or cluster-wide CA trust")
    elif $run == "workload_nodes" then
      check($system.orchestratorVersion == "1.37" and $pools[0].orchestratorVersion == "1.37" and
            all($changes[]; (.type | startswith("azurerm_monitor_data_collection_rule")) | not); "nodes stage or external monitoring")
    elif $run == "minimal_management" or $run == "single_colour" then
      check($system.nodeLabels["platform.plural.sh/stack-runner"] == "true"; "no schedulable runner")
    elif $run == "blue_to_green" or $run == "green_to_blue" or $run == "finish_upgrade" then
      check($system.nodeLabels["platform.plural.sh/stack-runner"] == "false" and
            ([$pools[] | select(.nodeLabels["platform.plural.sh/stack-runner"] == "true")] | length) == 1; "runner handoff")
    else . end;

  inputs |
  if .type == "test_plan" and (negative | not) then verify | empty
  elif .type == "diagnostic" and .diagnostic.severity == "error" and (negative | not) then
    ([.diagnostic.range.filename, .diagnostic.range.start.line, .diagnostic.summary] | map(select(. != null) | tostring) | join(" - "))
  elif .type == "test_run" and .test_run.progress == "complete" then .["@message"]
  elif .type == "test_summary" then
    if .test_summary.status == "pass" then .["@message"] else error(.["@message"]) end
  else empty end
'

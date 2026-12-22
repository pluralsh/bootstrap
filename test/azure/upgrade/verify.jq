# Compare each plan with its own starting state. Do not log state or plans.
def resources: .resources[]?, (.child_modules[]? | resources);
def azure: .mode == "managed" and (.type | test("^(azapi|azurerm)_"));
def check($ok; $why): if $ok then . else error($why) end;

def expected_moves($prefix; $aks; $key):
  (if $prefix == "" then ["cert-manager", "external-dns", "plural-runtime"] else ["stacks"] end) as $credentials |
  reduce $credentials[] as $name ({
    ($aks + "azurerm_kubernetes_cluster.main"): ($aks + "module.cluster.azapi_resource.this"),
    ($aks + "azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy[\"\($key)\"]"): ($aks + "azapi_resource.rotating_pool[\"\($key)\"]"),
    ($aks + "azurerm_log_analytics_solution.main[0]"): ($aks + "azurerm_log_analytics_solution.main"),
    ($aks + "azurerm_log_analytics_workspace.main[0]"): ($aks + "azurerm_log_analytics_workspace.main")
  };
    ($prefix + "azurerm_federated_identity_credential." + $name) as $from |
    .[$from] = ($from + "[0]")
  );

def verify($root; $scenario; $old; $all):
  (if $root == "mgmt" then "module.mgmt." else "" end) as $prefix |
  ($prefix + "module.aks.") as $aks |
  ($aks + "azapi_update_resource.aks_cluster_post_create") as $patch |
  ($old[$aks + "azurerm_kubernetes_cluster.main"]) as $cluster |
  $cluster.default_node_pool[0] as $system |
  (if $root == "mgmt" then "green" else "plural" end) as $key |
  $old[$aks + "azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy[\"\($key)\"]"] as $pool |
  $cluster.kubernetes_version as $version |
  ($all | INDEX(.address))[$aks + "terraform_data.container_insights[0]"] as $marker |
  check($marker.previous_address == ($aks + "null_resource.kubernetes_cluster_name_keeper") and
        $marker.change.actions == ["no-op"] and $marker.change.after.input == null and
        $marker.change.after.triggers_replace.name == $cluster.name;
        "\($root): 9.2.0 name keeper was not retained for auto monitoring") |
  ($all | map(select(azure))) as $changes |
  ($changes | INDEX(.address)) as $after |
  $after[$aks + "module.cluster.azapi_resource.this"].change.after as $target |
  $target.body.properties as $p |
  $after[$aks + "azapi_resource.rotating_pool[\"\($key)\"]"].change.after as $nodes |
  $nodes.body.properties as $n |

  # The legacy fixture omits useAADAuth. Adding even a false flag changes the request.
  (if $scenario == "managed" then
     {enabled: true, config: {useAADAuth: "true", logAnalyticsWorkspaceResourceID:
       "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/logging/providers/Microsoft.OperationalInsights/workspaces/external"}}
   elif $scenario == "disabled" then {enabled: false, config: null}
   elif $scenario == "absent" then null
   else {enabled: true, config: {logAnalyticsWorkspaceResourceID: $cluster.oms_agent[0].log_analytics_workspace_id}}
   end) as $expected |
  check($p.addonProfiles.omsagent == $expected and
        ($p.addonProfiles | has("omsagent")) == ($scenario != "absent");
        "\($root): \($scenario) monitoring changed during migration") |
  check(all($changes[]; (.type | startswith("azurerm_monitor_data_collection_rule") | not)) and
        all($changes[] | select(.type | startswith("azurerm_log_analytics_")); .change.actions == ["no-op"]);
        "\($root): monitoring infrastructure changed") |
  check(($old | length) == (if $root == "mgmt" then 27 else 11 end); "\($root): incomplete Azure fixture") |
  check(($old | keys) == ([$changes[] | select(.change.before != null) | .previous_address // .address] | sort);
        "\($root): existing resource missing from plan") |
  ([$changes[] | select((.change.actions | index("delete")) != null) | .address]) as $deletes |
  check($deletes == []; "\($root): deletion or replacement at \($deletes)") |
  ([$changes[] | select(.previous_address) | {key: .previous_address, value: .address}] | from_entries) as $moves |
  check($moves == expected_moves($prefix; $aks; $key); "\($root): unexpected resource moves") |
  check([$changes[] | select(.change.actions == ["forget"]) | .address] == [$patch];
        "\($root): only the superseded version patch may be forgotten") |
  check(([$changes[] | select(.change.actions == ["create"]) | .address] | sort) ==
        (["azapi_resource_action.this_admin_kubeconfig[0]", "azapi_resource_action.this_user_kubeconfig[0]",
          "azapi_update_resource.default_agent_pool[0]", "azapi_update_resource.kubernetes_version[0]"] |
         map($aks + "module.cluster." + .)); "\($root): unexpected Azure creation") |
  check(all($changes[] | select(.change.before != null and .address != $patch);
        .change.before.id == .change.after.id and .change.before.name == .change.after.name);
        "\($root): resource ID or name changed") |
  # A shared mock ID would hide a role or credential bound to the wrong identity.
  ([$changes[] | select(.type == "azurerm_user_assigned_identity") | .change.before]) as $identities |
  (if $root == "mgmt" then 3 else 1 end) as $count |
  check(([$identities[].id // empty] | unique | length) == $count and
        ([$identities[].principal_id // empty] | unique | length) == $count;
        "\($root): expected \($count) distinct managed identities and principals") |
  check(all($changes[] | select(.type == "azurerm_role_assignment" or .type == "azurerm_federated_identity_credential");
        .change.actions == ["no-op"]); "\($root): IAM binding changed") |

  check($version == (if $root == "mgmt" then "1.37" else "1.36" end) and
        $system.orchestrator_version == $version and $pool.orchestrator_version == $version and
        $p.kubernetesVersion == $version and $p.agentPoolProfiles[0].orchestratorVersion == $version and
        $n.orchestratorVersion == $version and
        $after[$aks + "module.cluster.azapi_update_resource.kubernetes_version[0]"].change.after.body.properties.kubernetesVersion == $version and
        $after[$aks + "module.cluster.azapi_update_resource.default_agent_pool[0]"].change.after.body.properties.orchestratorVersion == $version;
        "\($root): Kubernetes upgrade in migration") |
  check($target.name == $cluster.name and $target.id == $cluster.id and
        $p.agentPoolProfiles[0].vmSize == $system.vm_size and $p.agentPoolProfiles[0].vnetSubnetID == $system.vnet_subnet_id and
        $nodes.name == $pool.name and $nodes.id == $pool.id and $n.vmSize == $pool.vm_size and
        $n.vnetSubnetID == $pool.vnet_subnet_id and $n.enableAutoScaling and
        $n.minCount == $pool.min_count and $n.maxCount == $pool.max_count and
        ($n.nodeLabels // {}) == ($pool.node_labels // {});
        "\($root): cluster or pool identity, subnet, VM size, scaling or labels changed") |
  "\($root): \($old|length) existing Azure addresses, \($moves|length) moves, Kubernetes \($version), \($scenario) monitoring preserved";

def verify_replan($root; $applied; $changes):
  ([$changes[] | select(.change.actions != ["no-op"] or .previous_address) | .address]) as $drift |
  check(($applied | length) > 0 and $applied == ([$changes[].address] | sort);
        "\($root): follow-up inventory differs from the applied state") |
  check($drift == []; "\($root): unexpected follow-up changes at \($drift)") |
  "\($root): no changes on the second plan";

def verify_owned($root; $scenario; $changes):
  ($changes | INDEX(.address)) as $plan |
  $plan["module.aks.module.cluster.azapi_resource.this"].change.after as $cluster |
  $cluster.body.properties.addonProfiles.omsagent as $agent |
  $plan["module.aks.azurerm_monitor_data_collection_rule.container_insights[0]"].change as $rule |
  $plan["module.aks.azurerm_monitor_data_collection_rule_association.container_insights[0]"].change as $link |
  $plan["module.aks.terraform_data.container_insights[0]"].change as $marker |
  check($agent.enabled and $agent.config.useAADAuth == "true" and $marker.after.input == "managed";
        "\($root): auto did not select managed identity") |
  if $scenario == "generated" then
    check($plan["azurerm_resource_group.main[0]"].change.after_unknown.name and
          $rule.actions == ["create"] and $link.actions == ["create"];
          "mgmt: must plan monitoring before the resource group name is known") |
    "mgmt: managed monitoring planned with a generated resource group name"
  else
    check($rule.actions == ["no-op"] and $link.actions == ["no-op"] and
          $rule.after.id != null and $link.after.id != null and
          $link.after.data_collection_rule_id == $rule.after.id and $link.after.target_resource_id == $cluster.id and
          $agent.config.logAnalyticsWorkspaceResourceID == $plan["module.aks.azurerm_log_analytics_workspace.main"].change.after.id and
          $rule.after.destinations[0].log_analytics[0].workspace_resource_id == $agent.config.logAnalyticsWorkspaceResourceID;
          "\($root): monitoring rule, association or workspace changed") |
    check($marker.actions == (if $scenario == "resume" then ["create"] else ["no-op"] end) and
          all($changes[] | select(.address != "module.aks.terraform_data.container_insights[0]"); .change.actions == ["no-op"]);
          "\($root): unexpected changes when returning to auto") |
    (if $scenario == "resume" then "pre-auto cluster" else "new cluster on second plan" end) as $case |
    "\($root): \($case) retains managed identity, rule and association"
  end;

reduce inputs as $event ({};
  ($event["@testrun"] // "" | split("_")) as $parts |
  $parts[-1] as $root |
  # Terraform verifies expect_failures and can emit diagnostics and partial plans even on success.
  if $parts[0] == "missing" then
    if $event.type == "test_run" and $event.test_run.status == "pass" then
      .results[$root].missing = "\($root): blocked silent recovery without Container Insights"
    else . end
  elif $event.type == "test_state" and $parts[0] == "old" then
    .old[$root] = ([$event.test_state.root_module | resources |
      select(azure) | {key: .address, value: .values}] | from_entries)
  elif $event.type == "test_state" and $parts[0] == "apply" then
    .applied[$root] = ([$event.test_state.root_module | resources | select(.mode == "managed") | .address] | sort)
  elif $event.type == "test_plan" and $event["@testrun"] == "pool_changes" then
    ($event.test_plan.resource_changes | INDEX(.address)) as $plan |
    check($plan["module.aks.azapi_resource.rotating_pool[\"workers\"]"].change.actions == ["create", "delete"] and
          $plan["module.aks.azapi_resource.fixed_pool[\"fixed\"]"].change.actions == ["delete", "create"] and
          $plan["module.aks.azapi_resource.rotating_pool[\"apps\"]"].change.actions == ["update"];
          "max_pods must rotate, os_disk_type must replace the fixed pool and scaling must update in place") |
    .pools = true
  elif $event.type == "test_plan" then
    (if ($parts | length) == 1 then "legacy" else $parts[0] end) as $scenario |
    [$event.test_plan.resource_changes[] | select(.mode == "managed")] as $changes |
    .results[$root][$scenario] = (
      if $scenario == "replan" then verify_replan($root; .applied[$root]; $changes)
      elif $event["@testfile"] == "ownership.tftest.hcl" then verify_owned($root; $scenario; $changes)
      else verify($root; $scenario; .old[$root]; $changes) end)
  elif $event.type == "diagnostic" and $event.diagnostic.severity == "error" then
    error([$event.diagnostic.range.filename, $event.diagnostic.range.start.line, ($event.diagnostic.summary | split("\n")[0])] | join(" "))
  elif $event.type == "test_summary" then .status = $event.test_summary.status
  else . end
) |
check(.status == "pass" and .pools and (.results|keys) == ["mgmt", "workload"] and
      .results.mgmt.generated and
      all(.results[]; del(.generated) | keys == ["absent", "disabled", "legacy", "managed", "missing", "replan", "resume", "second"]);
      "both callers must cover migration, follow-up, new and pre-auto managed states") |
.results[][]

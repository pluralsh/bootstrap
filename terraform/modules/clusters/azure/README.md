# AKS setup and migration

Both the management cluster and workload stacks use the [Azure Verified Module for AKS 0.11.0](https://github.com/Azure/terraform-azurerm-avm-res-containerservice-managedcluster/tree/v0.11.0) through [the shared AKS module](aks/main.tf). The migration below covers the original `Azure/aks/azurerm` 9.2.0 module and its Git-pinned equivalent.

**Migrate one state at a time.** Keep the Kubernetes versions, pool keys, VM sizes, resource group, network, identities and backend unchanged for the first plan. Finish any blue/green handoff first. Do not use `plural up` for this migration. It can overwrite files and apply changes before you review a plan.

## Requirements

- `plural up` uses local Terraform `>= 1.11, < 2.0`. New Azure management stacks use Terraform `1.14` because the CLI and the stack write to the same backend. New Azure workload stacks use OpenTofu `1.13.11` with `spec.configuration.terraform.tofu: true`. Before creating workload stacks, check that Console and the deployment operator support the OpenTofu runner and that the matching `-tofu-1.13.11` image is available.
- Use `hashicorp/azurerm ~> 4.81` and `Azure/azapi ~> 2.14`. Both providers must target the same tenant and subscription. [AzureRM 4 requires an explicit subscription](https://registry.terraform.io/providers/hashicorp/azurerm/4.81.0/docs/guides/4.0-upgrade-guide). Set `subscription_id` or `ARM_SUBSCRIPTION_ID` in custom roots. Preserve the runner's OIDC settings and token file.
- The identity needs AKS and agent pool read/write access, user and admin credential actions, the existing networking and role assignment permissions, and permission to manage the monitoring resources it owns. The AKS API must be reachable by the Kubernetes, Helm and Plural providers. Keep local AKS accounts enabled for the existing certificate-based provider setup. State and saved plans contain credentials even when outputs are marked sensitive.
- Check regional AKS version, VM availability, quota, subnet space and any Azure policies. For a fresh cluster the two-node system pool uses `Standard_D4s_v3` to meet the [four-vCPU system pool minimum](https://learn.microsoft.com/en-us/azure/aks/use-system-pools). This can increase cost compared with the former two-vCPU size. Use `system_pool_vm_size` to choose another supported size on creation. Existing clusters keep the detected `nodepool` size and node resource group. Only an HTTP 404 is treated as absence.

## Update a generated repository

Changing the bootstrap repository does not update an existing installation. Merge the relevant changes into the generated files, preserving local modifications.

| Bootstrap source | Installation destination | What to keep |
| --- | --- | --- |
| `terraform/modules/clusters/azure/` | `terraform/modules/clusters/azure/` | Include the entire `aks/` subdirectory, even for management-only installations. |
| `terraform/clouds/azure/` | `terraform/mgmt/cluster/` | Keep the directory layout and the module name `aks` for state moves. |
| `templates/providers/bootstrap/azure.tf` | `terraform/mgmt/provider.tf` | Reconcile version constraints manually. The CLI skips existing provider files. Preserve the rendered account settings, backend, key and credentials strategy. |
| `templates/setup/providers/azure.tf` | `terraform/mgmt/mgmt.tf` | Keep existing inputs to `module "mgmt"`. |
| `setup/stacks/mgmt.yaml` | `bootstrap/stacks/mgmt.yaml` | Set `spec.git.folder` to `terraform` and `spec.workdir` to `mgmt`. Preserve the service account, environment and runner selector. |
| Bootstrap cluster template or Azure fleet catalog | Each existing Azure workload InfrastructureStack | Preserve `manageState`, the stack name, source folder and current version variables. |

Keep existing stacks on a compatible runner during the AKS migration. For Terraform stacks, the tested runner is `1.14` (Terraform 1.14.9). Switch engines separately and require a no-change plan against the existing state.

The management runner receives only the contents of `spec.git.folder`. Packaging `terraform/` includes the shared AKS module while `workdir: mgmt` keeps the original root and backend. Changes elsewhere under `terraform/` can now trigger a management plan.

Update the installation's workload module and runners before generating more Azure clusters from the fleet catalog. A workload stack uses `plrl/azure/identity` and `plrl/network/<tier>`. The VNet location takes precedence over the optional `region` input and resource group location. Confirm that `sn_subnet_id` and the selected region match. Other clouds and separate Azure application or core infrastructure roots can keep their existing versions.

## Choose a Container Insights migration path

**Leave `container_insights_mode` unset for a standard 9.2.0 migration.** The default, `"auto"`, uses the cluster name keeper in Terraform state to recognize these clusters. Terraform moves the keeper into a local record that retains the decision across plans. Bootstrap reads the live add-on settings on each run and keeps the existing Log Analytics workspace and Container Insights solution.

New clusters use managed identity and a bootstrap-owned collection rule, even when Terraform creates the resource group in the same run. Clusters already using bootstrap's rule and association keep both. If you imported a cluster or removed the 9.2.0 keeper before migrating, check ownership and set `"preserve"` explicitly when bootstrap does not own the rule. Without either state record, `"auto"` assumes bootstrap manages monitoring.

| Operation | `container_insights_mode` |
| --- | --- |
| Keep the current add-on on an existing cluster | `"preserve"` retains the workspace and authentication. Disabled or absent monitoring stays off. External collection rules and associations stay external. |
| Use managed identity with a bootstrap-owned rule | `"managed"` creates a Linux rule and associates it with AKS. |
| Managed identity and an independently managed rule and association | `"external_rule"`. Confirm the external rule targets the intended workspace and cluster. |
| Switch from legacy authentication after the module migration | Use `"disabled"` to turn off the add-on. Confirm monitoring is disabled, then use `"managed"` or `"external_rule"` in a separately reviewed plan. |

[Microsoft requires disabling legacy monitoring before enabling managed identity](https://learn.microsoft.com/en-us/azure/azure-monitor/containers/container-insights-authentication). Schedule the ingestion gap. The disabled stage preserves the workspace and its retained logs. Check dashboards and alerts for `ContainerLogV2` after re-enabling. For the bootstrap-managed rule, review the one-minute collection interval and [default stream group](https://learn.microsoft.com/en-us/azure/azure-monitor/containers/kubernetes-monitoring-enable) for cost and filtering.

Keep explicit overrides set while you need them. Switching from bootstrap-managed monitoring to `"preserve"`, `"external_rule"` or `"disabled"` plans deletion of the owned rule and association. Returning to `"auto"` restores the saved default. Applying `"managed"` retires the legacy keeper, so subsequent `"auto"` runs retain the rule.

If AKS returns 404 while `"auto"` or `"preserve"` is preserving monitoring, Terraform stops because it cannot recover the live add-on settings. Verify the subscription, resource group and cluster name. For an intentional rebuild, explicitly choose `"managed"`, `"external_rule"` or `"disabled"` before planning again.

## Inspect the migration plan

1. Confirm the account, tenant, subscription, state backend, workspace and lock. Arrange an encrypted, recoverable backend snapshot. Pause concurrent runs and keep stack approval enabled.
2. Start with a representative non-production workload. Review management separately, including database, private DNS, devboxes and the runner identity. For managed stacks use the stack's normal planning path. For a correctly configured standalone root, run the following in that root.

   ```sh
   terraform init -upgrade
   terraform validate
   terraform plan
   ```

3. Review the dependency lock changes, including unrelated changes selected by `-upgrade`. Check the full plan with refresh enabled. A live plan can contact Azure and register resource providers, so run it only with the appropriate authorization. The [state moves](aks/moved.tf) run automatically. Do not remove, import or manually move objects for a standard 9.2.0 state.

Addresses below are relative to `module.mgmt.module.aks` for generated management roots or `module.aks` for workloads. Substitute the actual pool key for `key`.

| Original address | Expected destination or action |
| --- | --- |
| `azurerm_kubernetes_cluster.main` | `module.cluster.azapi_resource.this` through AVM's own [AzureRM move](https://github.com/Azure/terraform-azurerm-avm-res-containerservice-managedcluster/blob/v0.11.0/main.tf) |
| `azurerm_kubernetes_cluster_node_pool.node_pool_create_before_destroy["key"]` | `azapi_resource.rotating_pool["key"]` with its existing name and suffix |
| `azurerm_kubernetes_cluster_node_pool.node_pool_create_after_destroy["key"]` | `azapi_resource.fixed_pool["key"]` with its existing name |
| `azurerm_log_analytics_workspace.main[0]` and `azurerm_log_analytics_solution.main[0]` | Their corresponding unindexed `main` addresses |
| `azapi_update_resource.aks_cluster_post_create` | Forget the old update action without destroying its target. AVM owns version updates. |
| `null_resource.kubernetes_cluster_name_keeper` | `terraform_data.container_insights[0]` records the automatic choice. Other obsolete Terraform-only keepers may disappear. |

With Workload Identity enabled, the existing stack and DNS/cert-manager federated credentials move to index `[0]` in their parent modules. Their issuer, subject, audience and identity must stay the same. In-place AKS updates, AVM's version and system-pool update actions and credential lookups can appear in the plan. During migration, stop if the add-on settings or monitoring resources would change.

The module checks the existing `nodepool` by name, verifies its subnet and the cluster's region, and rejects an explicit system VM size mismatch. On a new resource group these checks can be deferred until the group ID is known. The default node resource group name follows `MC_<resource-group>_<cluster>_<region>`. Use `node_resource_group` for a custom name at creation.

The AzureRM upgrade preserves the previous subnet policy settings and uses the storage account ID for the devbox snapshot container. [AzureRM supports this container transition without recreation](https://registry.terraform.io/providers/hashicorp/azurerm/4.81.0/docs/resources/storage_container). Keep the original account and container name unchanged.

**Stop on any unexpected creation, replacement or deletion.** Check the AKS ID, DNS prefix, node group, pool names, subnet, Azure CNI Overlay, Cilium, role scopes, federation, workspace, snapshot storage, database and private DNS. The first plan creates a local `terraform_data.pool_settings` record for each user pool. Keep pool settings unchanged while establishing this baseline. A different VM size can replace a user pool even on the first plan. Changing pool keys or `create_before_destroy` changes the resource address. Review any nonstandard state or out-of-band changes before proceeding.

After an approved rollout, require a clean follow-up plan. Check API connectivity, Plural registration, runner scheduling, DNS and cert-manager federation, autoscaling, log ingestion and disk snapshots. For devboxes also check NAP and storage access. Before any state transition, reverting the local configuration and lock file is sufficient to abandon the change. After a state transition, pause runs and reconcile state and Azure together. The reverse AzAPI-to-AzureRM move is not automatic. Never restore stale state over live changes.

## Routine changes after migration

- **Kubernetes upgrades** use `next_kubernetes_version` for the control plane. Keep `kubernetes_version` at the current node version for the first rollout. Once healthy, set it to the target and clear or align `next_kubernetes_version`. Use supported increments. All workload pools follow the node stage.
- **Management blue/green** uses blue for even minor versions and green for odd versions. The first stage creates the new runner pool, transfers the runner label and taints the old pool with `NoSchedule`. Verify runner and workload placement before the second stage removes the old pool. A taint alone does not evict running pods. Patch upgrades and single-colour configurations keep the current pool. The system pool can run stack jobs if no suitable user pool is configured.
- **Node pools** retain the original map keys and [input names](aks/variables.tf). [Azure CNI powered by Cilium requires Linux](https://learn.microsoft.com/en-us/azure/aks/azure-cni-powered-by-cilium#limitations). Rotating names allow eight lowercase alphanumeric characters before a four-character suffix. Fixed names allow twelve. Start names with a letter. Autoscaled pools need bounds and an initial count inside them. Subsequent node counts belong to the autoscaler. After migration, changing settings such as max pods, disk size or type, priority or availability zones replaces the affected pool. Rotating pools create the successor first, while fixed-name pools delete the old pool first. Budget for overlap or disruption accordingly.
- **Workload Identity and devboxes** stay enabled by default. Keep the existing OIDC issuer and check the subscription's [autoscaler and NAP feature](https://learn.microsoft.com/en-us/azure/aks/migrate-from-autoscaler-to-node-auto-provisioning) registration permissions. Devboxes use NAP without default NodePools and keep CSI snapshots. Disabling Workload Identity requires disabling devboxes first and breaks services that rely on federation. Turning off devboxes on an existing installation can remove snapshot storage. [An enabled OIDC issuer cannot be disabled](https://learn.microsoft.com/en-us/azure/aks/use-oidc-issuer).
- **Custom trust** requires a separate security review. AKS [retired per-pool custom CA trust](https://learn.microsoft.com/en-us/azure/aks/custom-certificate-authority). Remove the retired setting using Microsoft's migration guidance. Only if the CA is appropriate for every node, set `custom_ca_trust_certificates` to a list of base64-encoded public CA certificates. Changing the list can reimage nodes.

## Local regression checks

The [Azure AKS workflow](../../../../.github/workflows/azure.yaml) validates the management root with Terraform 1.14.9 and the workload root with OpenTofu 1.13.11. The management test also needs Go 1.23+ and yq v4. It renders the CLI templates including cloud registration, checks the runner and version, and validates both the local setup and a fresh stack archive containing only the configured Git folder. Both checks download public dependencies with the backend disabled and need no Azure credentials.

```sh
go test -v test/azure/management_stack_test.go
```

The workload stack test uses the Plural CLI, zsh, yq v4 and jq to render the cluster creation template locally. It checks OpenTofu 1.13.11 and Kubernetes 1.37 for new Azure clusters, resource group handling and the unchanged AWS and GCP settings.

```sh
zsh test/azure/workload_stack.zsh
tofu -chdir=terraform/modules/clusters/azure init -backend=false -upgrade
tofu -chdir=terraform/modules/clusters/azure validate
```

With Terraform 1.14.9, zsh and jq available, initialize the test directory and run the [mock suite](https://developer.hashicorp.com/terraform/language/tests/mocking).

```sh
terraform -chdir=test/azure init -backend=false
zsh test/azure/verify.zsh
```

Initialization downloads modules and providers. The suite checks that only management requests the extra portal and network metadata for its legacy outputs. A synthetic fixture covers custom pool names, mixed versions and autoscaler drift. The verifier checks the generated AVM requests and migration actions without printing the plan.

### Rehearse the two 9.2.0 migrations

The [generator](../../../../test/azure/upgrade/generate.zsh) needs bootstrap commit `95ce1fe` in local Git history. It runs both original callers of the [pinned AKS module](https://github.com/Azure/terraform-azurerm-aks/tree/a35c7f8216790eea8a8e33a32ae548862b02e98f) in temporary roots. Their original constraints resolve to AzureRM 3.117.1 and AzAPI 1.15.0. The generator pins these versions and mocks all provider calls. The old example lock predates those constraints.

```sh
zsh test/azure/upgrade/generate.zsh --check
zsh test/azure/upgrade/verify.zsh
```

Use `--write` to regenerate the checked-in fixtures. Only selected resource arguments and addresses are carried forward. The generator normalizes the random pool suffix, supplies a synthetic kubelet principal and translates renamed provider fields. The management fixture covers a cloud installation without a database on 1.37. The workload fixture uses 1.36. Both test automatic preservation with legacy authentication, managed identity using an external workspace, disabled monitoring and an absent add-on. The legacy case also runs a mock apply and requires a clean second plan. Separate tests cover new clusters, a generated resource group name and existing bootstrap-owned rules and associations.

Terraform tests resolve one version per provider. The replay therefore recreates each fixture in memory with the new schemas before planning against the actual management or workload module. It checks resource moves, names, IDs, IAM, Kubernetes versions and deletion or replacement actions. This does not exercise provider-private state upgrades, live refresh or Azure API behavior. Review a real plan for each state before rollout.

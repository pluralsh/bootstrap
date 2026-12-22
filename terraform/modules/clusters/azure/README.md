# AKS setup and migration

Management and workload clusters share the [AKS module](aks/main.tf), which uses [Azure Verified Module 0.11.0](https://github.com/Azure/terraform-azurerm-avm-res-containerservice-managedcluster/tree/v0.11.0).

**Existing clusters on AKS module 9.2.0** (Registry or Git pin) — migrate one state at a time, starting with a non-production workload. **Do not run `plural up` for migration.** It can overwrite files and apply changes before you review the plan.

**New clusters** — check the [requirements](#requirements) and use the current bootstrap templates. Skip the state migration. The default system pool uses two `Standard_D4s_v3` nodes. To choose another [supported size](https://learn.microsoft.com/en-us/azure/aks/use-system-pools), set `system_pool_vm_size` at creation.

## Requirements

| Component | Configuration |
| --- | --- |
| Management | Terraform `>= 1.11, < 2.0`. The CLI and stack share a backend. New stacks use Terraform `1.14`. |
| Workloads | Keep the current engine for migration. Terraform `1.14.9` is tested. New stacks use OpenTofu `1.13.11` with `spec.configuration.terraform.tofu: true`. Check Console, deployment operator and runner image support first. |
| Providers | AzureRM `~> 4.81` and AzAPI `~> 2.14` must target the same tenant and subscription. Custom roots need [an explicit subscription](https://registry.terraform.io/providers/hashicorp/azurerm/4.81.0/docs/guides/4.0-upgrade-guide) via `subscription_id` or `ARM_SUBSCRIPTION_ID`. |

- **Access** — verify AKS API connectivity, local accounts for certificate authentication and the runner's OIDC settings. Check permissions for AKS, pools, user and admin credentials, networking, role assignments and monitoring.
- **Capacity** — check Kubernetes and VM availability in the region, regional and VM family quotas, subnet space and Azure policies.

## 1. Prepare the existing installation

- Finish any blue/green handoff. Pause concurrent runs and keep stack approvals enabled.
- Verify the tenant, subscription, backend, workspace and state lock. Take a recoverable encrypted backup. State and saved plans can contain credentials.
- Keep Kubernetes versions, pool keys, VM sizes, `create_before_destroy`, resource groups, network and identities unchanged. Schedule upgrades, resizing and engine changes separately.

Merge the following changes into the generated repository. Preserve local overrides and rendered values.

| Bootstrap source | Installation destination | What to check |
| --- | --- | --- |
| `terraform/modules/clusters/azure/` | Same path | Include all of `aks/`, even for management-only installations. |
| `terraform/clouds/azure/` | `terraform/mgmt/cluster/` | Keep the `aks` module name and directory layout. |
| `templates/providers/bootstrap/azure.tf` | `terraform/mgmt/provider.tf` | Update constraints manually. Keep the backend, key and authentication settings. |
| `templates/setup/providers/azure.tf` | `terraform/mgmt/mgmt.tf` | Keep the existing `mgmt` inputs. |
| `setup/stacks/mgmt.yaml` | `bootstrap/stacks/mgmt.yaml` | Set `spec.git.folder: terraform` and `spec.workdir: mgmt`. Keep the runner selector, service account and environment. |
| Cluster template or fleet catalog | Each Azure workload stack | Keep the stack name, `manageState`, source folder and version inputs. |

The management runner needs the whole `terraform/` folder to resolve the shared module. Changes anywhere under it can trigger a plan. For workloads, check `plrl/azure/identity` and `plrl/network/<tier>`. The subnet's VNet location takes precedence over `region` and the resource group location.

### Container Insights

Leave `container_insights_mode` at `"auto"` for a standard 9.2.0 state. The cluster name keeper tells Terraform to preserve existing monitoring, including a disabled or absent add-on.

**Imported cluster or missing keeper?** Check who owns the collection rule and association. Without the keeper or a saved monitoring decision, `"auto"` assumes bootstrap owns them. Set `"preserve"` if another system owns them or monitoring must stay off. If AKS returns 404 during preservation, verify the subscription, resource group and cluster name before proceeding.

## 2. Review the plan

Use the stack's normal planning workflow. For a standalone Terraform root, run these commands from that root with the correct backend and authorized Azure identity. A live plan can register resource providers.

```sh
terraform init -upgrade
terraform validate
terraform plan
```

Review all dependency lock changes and the full refreshed plan. The [state moves](aks/moved.tf) run automatically. A standard migration needs no manual state moves, imports or removals. Look for AKS resources under `module.mgmt.module.aks` for management or `module.aks` for workloads.

| Expected changes | Stop and investigate |
| --- | --- |
| AVM moves the existing cluster to `module.cluster.azapi_resource.this`. In-place updates and credential lookups can appear. | Cluster replacement or changes to its ID, DNS prefix, region, node resource group, subnet, Azure CNI Overlay or Cilium. |
| Pools move to `azapi_resource.rotating_pool` or `azapi_resource.fixed_pool`. Each user pool gains a `terraform_data.pool_settings` record. | Pool replacement, changed keys, names or suffixes, or a different system pool size. Omit `system_pool_vm_size` or match the existing `nodepool`. |
| Log Analytics resources lose their `[0]` index. The name keeper moves to `terraform_data.container_insights[0]`. | Changes to the monitoring add-on, authentication, workspace, rule or association. |
| Federated credentials move to `[0]` when Workload Identity is enabled. AzureRM uses the storage account ID for the snapshot container. | Changes to issuer, subject, audience, role scopes, snapshot storage, database or private DNS. |

**Stop on any unexpected creation, replacement or deletion.** The old `aks_cluster_post_create` action is removed from state without destroying the cluster. Review management and each workload independently.

## 3. Verify before moving on

After each approved rollout, verify the cluster before starting the next migration.

- [ ] A follow-up plan shows **no changes**.
- [ ] AKS and Plural report healthy clusters and the original Kubernetes versions. Stack jobs schedule successfully.
- [ ] DNS, cert-manager, autoscaling and log ingestion work as before.
- [ ] If Devboxes are enabled, check node auto-provisioning and open a terminal. Confirm a file in the home directory survives suspend and resume.
- [ ] For block storage, check that the Devbox Azure Disk CSI VolumeSnapshot reports `readyToUse: true`.

**If you need to roll back**, first check whether state changed. If it did, pause runs and reconcile state with Azure. Terraform cannot reverse the AzAPI migration automatically. **Never restore stale state over live changes.** If state is unchanged, revert the configuration and dependency lock file.

## Changes to schedule separately

- **Kubernetes** — set `next_kubernetes_version` first. Once the control plane is healthy, update `kubernetes_version` and clear or align `next_kubernetes_version`. For management blue/green upgrades, verify the runner and workloads have moved before removing the old pool. `NoSchedule` leaves existing pods in place.
- **Pools** — check [replacement triggers](aks/pools.tf) and [input limits](aks/variables.tf). Rotating pools need quota for both pools during replacement. Fixed-name pools delete the old pool first. Check disruption budgets before draining.
- **Monitoring** — to [switch legacy authentication](https://learn.microsoft.com/en-us/azure/azure-monitor/containers/container-insights-authentication), apply `"disabled"` first, verify the add-on is off, then separately apply `"managed"` for a bootstrap-owned rule or `"external_rule"` for an existing external rule. Expect an ingestion gap. Leaving `"managed"` can delete the owned rule and association. Applying `"managed"` retires the legacy keeper.
- **Identity and storage** — keep the [OIDC issuer](https://learn.microsoft.com/en-us/azure/aks/use-oidc-issuer) and Workload Identity enabled for federated services. Disabling Devboxes can remove snapshot storage.
- **Custom CAs** — follow the [per-pool trust migration guide](https://learn.microsoft.com/en-us/azure/aks/custom-certificate-authority). Set `custom_ca_trust_certificates` only after reviewing trust across all nodes. Supply base64-encoded public CA certificates. Changes can reimage nodes.

See [local regression checks](../../../../test/azure/README.md) for the mock migration tests and their limits.

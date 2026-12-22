# AKS regression checks

Run these commands from the bootstrap repository root. The [Azure AKS workflow](../../.github/workflows/azure.yaml) uses Terraform 1.14.9 and OpenTofu 1.13.11. You also need Go 1.23+, the Plural CLI, zsh, jq, yq v4 and commit `95ce1fe` in local Git history. Initialization downloads public dependencies. The checks use disabled backends and require no Azure credentials.

## Validate generated stacks

The management test validates both the CLI setup and the archive the stack runner receives. The workload test checks the Azure runner and Kubernetes defaults, resource group handling and unchanged AWS and GCP settings.

```sh
go test -v -count=1 test/azure/management_stack_test.go
zsh test/azure/workload_stack.zsh
tofu -chdir=terraform/modules/clusters/azure init -backend=false -upgrade
tofu -chdir=terraform/modules/clusters/azure validate
```

## Check plans and rehearse both migrations

```sh
terraform -chdir=test/azure init -backend=false
zsh test/azure/verify.zsh
zsh test/azure/upgrade/generate.zsh --check
zsh test/azure/upgrade/verify.zsh
```

The [generator](upgrade/generate.zsh) runs the original 9.2.0 management and workload configurations with mock providers pinned to AzureRM 3.117.1 and AzAPI 1.15.0. Use `--write` instead of `--check` only when intentionally regenerating the fixtures.

The replay uses the new provider schemas to check resource moves, names, IDs, IAM, Kubernetes versions, monitoring ownership and replacement actions. The legacy monitoring case also requires a clean second plan after a mock apply.

**Coverage limit** — mocks cannot verify provider-private state upgrades, live refresh, Azure API behavior or downtime. Review a [live migration plan](../../terraform/modules/clusters/azure/README.md#2-review-the-plan) for each state before rollout.

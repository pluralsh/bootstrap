#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/../.."
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

check_workload_stack() {
  local cloud=$1 group=${2:-}
  local stack="$tmp/$cloud-${2-default}.yaml"

  print -r -- "Checking $cloud workload stack (resourceGroup='${2-unset}')"
  plural pr template --file /dev/stdin <<EOF
context:
  name: demo
  cloud: $cloud
  fleet: test
  tier: dev
  ${2+resourceGroup: '$group'}
spec:
  creates:
    templates:
      - source: templates/clusters/stack.yaml
        destination: "$stack"
EOF

  yq -o=json '.spec' "$stack" | jq -e --arg cloud "$cloud" --arg group "${group:-plural}" '
    .type == "TERRAFORM" and
    .git.folder == ("terraform/modules/clusters/" + $cloud) and
    (if $cloud == "azure" then
      .configuration == {version: "1.13.11", terraform: {tofu: true}} and
      .variables.kubernetes_version == "1.37" and
      .variables.resource_group_name == $group and
      .jobSpec.labels["azure.workload.identity/use"] == "true" and
      .jobSpec.serviceAccount == "stacks"
    else
      .configuration == {version: "1.8"} and
      (.variables | has("kubernetes_version") or has("resource_group_name") | not) and
      (has("jobSpec") | not)
    end)'
}

check_workload_stack azure
check_workload_stack azure ''
# A numeric resource group name must keep its leading zeros through YAML decoding.
check_workload_stack azure 001234
check_workload_stack aws
check_workload_stack gcp

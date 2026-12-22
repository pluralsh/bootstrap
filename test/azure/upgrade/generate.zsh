#!/bin/zsh
# Generate the inputs to the AVM tests using the last bootstrap commit on AKS 9.2.0.
set -euo pipefail
cd "${0:A:h}"
mode=${1:---check}
case $mode in
  --check|--write) ;;
  *) echo "usage: $0 [--check|--write]" >&2; exit 2 ;;
esac
base=95ce1fea5a165e38e2761febd0653748a4f1f3cd
pin=a35c7f8216790eea8a8e33a32ae548862b02e98f
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

git -C ../../.. archive "$base" terraform/clouds/azure terraform/modules/clusters/azure \
  templates/providers/bootstrap/azure.tf templates/setup/providers/azure.tf |
  tar -xf - -C "$tmp"

# Reproduce the cloud layout without any backend, provider authentication or live state.
mkdir "$tmp/mgmt"
cp -R "$tmp/terraform/clouds/azure" "$tmp/mgmt/cluster"
cp generate/kubelet.tf "$tmp/mgmt/cluster/iam_override.tf"
sed -e 's/{{ .Project }}/plural/g' -e 's/{{ .Cluster }}/plural/g' \
    -e 's/{{ .Region }}/centralus/g' -e 's/{{ .RequireDB }}/false/g' \
    "$tmp/templates/setup/providers/azure.tf" > "$tmp/mgmt/mgmt.tf"
sed -n '1,/^}/p' "$tmp/templates/providers/bootstrap/azure.tf" |
  sed '/backend "azurerm"/,/^  }/d' > "$tmp/mgmt/versions.tf"
cp -R "$tmp/terraform/modules/clusters/azure" "$tmp/workload"
sed '/^provider "azurerm"/,$d' "$tmp/terraform/modules/clusters/azure/versions.tf" > "$tmp/workload/versions.tf"

for root in mgmt workload; do
  dir="$tmp/$root"
  cp -R mocks "generate/$root.tftest.hcl" "$dir/"
  cp generate/providers.tf "$dir/provider_override.tf"
  terraform -chdir="$dir" init -backend=false -input=false -no-color > /dev/null
  jq -e --arg pin "$pin" '
    [.Modules[] | select(.Key == "mgmt.aks" or .Key == "aks") | .Source] ==
    ["git::https://github.com/Azure/terraform-azurerm-aks.git?ref=" + $pin]
  ' "$dir/.terraform/modules/modules.json" > /dev/null

  terraform -chdir="$dir" test -json -verbose | jq -S -f capture.jq > "$dir/captured.json"
  prefix=""
  out="fixtures/$root"
  if [[ $root == mgmt ]]; then
    prefix=module.mgmt.
    out+=/cluster
  fi
  for part in root aks; do
    dest="$out/resources.tf.json"
    if [[ $part == aks ]]; then
      prefix+=module.aks.
      dest="$out/aks/resources.tf.json"
    fi
    jq -e --arg prefix "$prefix" -f replay.jq "$dir/captured.json" > "$dir/$part.json"
    if [[ $mode == --write ]]; then
      cp "$dir/$part.json" "$dest"
    else
      diff -u "$dest" "$dir/$part.json"
    fi
  done
  echo "$root fixture verified against AKS 9.2.0"
done

#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
terraform init -backend=false -input=false
terraform test -json -verbose | jq -ner -f verify.jq

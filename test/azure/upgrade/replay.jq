# Terraform tests cannot load AzureRM 3 and 4 in the same state_key.
# Recreate each captured address under the current schema, preserving count
# and for_each keys so Terraform itself resolves the production moved blocks.
def config:
  if .[0].index == null then .[0].value
  elif .[0].index == "0" and length == 1 then .[0].value + {count: 1}
  elif all(.[]; .index | startswith("\"")) then
    (map({key: (.index | fromjson), value}) | from_entries) as $instances |
    .[0].value | with_entries(.value = ("${each.value." + .key + "}")) + {for_each: $instances}
  else error("unexpected instance keys") end;

to_entries |
map(. + (.key | capture("^(?<prefix>(?:module[.][^.]+[.])*)(?<type>[^.]+)[.](?<name>[^\\[]+)(?:\\[(?<index>.+)\\])?$"))) |
map(select(.prefix == $prefix)) |
group_by(.type, .name) |
if length == 0 then error("no Azure resources in " + $prefix) else
  reduce .[] as $group (
    {terraform: {required_providers: {azapi: {source: "Azure/azapi"}, azurerm: {source: "hashicorp/azurerm"}}}};
    .resource[$group[0].type][$group[0].name] = ($group | config)
  )
end

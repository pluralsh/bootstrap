mock_provider "azurerm" { source = "./mocks" }
mock_provider "azapi" {}
mock_provider "null" {}
mock_provider "tls" {}
mock_provider "plural" {}
mock_provider "plural" { alias = "cluster" }
override_data {
  target = data.plural_service_context.network
  values = { configuration = "{\"location\":\"centralus\",\"sn_subnet_id\":\"/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/plural/providers/Microsoft.Network/virtualNetworks/plural-network/subnets/plural-network-sn\"}" }
}
override_data {
  target = data.plural_service_context.identity
  values = { configuration = "{\"client_id\":\"test\",\"tenant_id\":\"test\",\"subscription_id\":\"test\"}" }
}
variables {
  tier  = "dev"
  fleet = "testing"
}
run "previous" {
  command = apply
}

mock_provider "azurerm" { source = "./mocks" }
mock_provider "azapi" {
  mock_resource "azapi_resource_action" {
    defaults = { output = { properties = { state = "Registered" } } }
  }
}
mock_provider "null" {}
mock_provider "tls" {}
mock_provider "plural" {}
mock_provider "time" {}
mock_provider "random" {
  mock_resource "random_string" {
    defaults = { result = "test1234" }
  }
}
run "previous" {
  command = apply
}

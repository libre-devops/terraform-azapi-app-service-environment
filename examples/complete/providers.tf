provider "azurerm" {
  features {}

  # azurerm 5 registers no resource providers by default, so name the ones this example needs: the
  # App Service Environment, and the virtual network, private DNS zone and records.
  resource_providers_to_register = [
    "Microsoft.Network",
    "Microsoft.Web",
  ]

  storage_use_azuread = true
  use_oidc            = true
}

# azapi creates the App Service Environment, its networking configuration and the reads behind the
# outputs. Microsoft.Web is registered by the azurerm provider block above.
provider "azapi" {
  use_oidc = true
}

# The route from terraform-azurerm-app-service-environment: the first run builds an ASE with the
# released azurerm module (mocked), the second plans this module against the same state. moved.tf
# must carry the ASE across as an in-place change, never a replacement.
#
# The ASE's id is not mocked for azapi here, so the id asserted below can only have come from the
# azurerm state. Without moved.tf the second run fails: the azurerm ASE would be destroyed and a new
# one created. Terraform test cannot assert plan actions; `terraform test -verbose` prints
# "azapi_resource.this[...] will be updated in-place (moved from azurerm_app_service_environment_v3.this[...])"
# and "Plan: 1 to add, 1 to change, 0 to destroy" (the add is the networking configuration).

mock_provider "azurerm" {
  mock_resource "azurerm_app_service_environment_v3" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Web/hostingEnvironments/ase-ldo-uks-tst-001"
    }
  }
}

mock_provider "azapi" {
  override_during = plan

  mock_data "azapi_resource" {
    defaults = {
      location = "uksouth"
    }
  }
}

variables {
  resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001"

  app_service_environments = {
    "ase-ldo-uks-tst-001" = {
      subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
    }
  }
}

run "azurerm_module_ase" {
  state_key = "ase"

  module {
    source  = "libre-devops/app-service-environment/azurerm"
    version = "5.0.1"
  }
}

run "moves_to_azapi_without_replacement" {
  command   = plan
  state_key = "ase"

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Web/hostingEnvironments/ase-ldo-uks-tst-001"
    error_message = "The ASE should keep the azurerm module's id: it must move, not be created again."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].identity[0].type == "SystemAssigned"
    error_message = "The first apply after the move should add the default system-assigned identity in place."
  }
}

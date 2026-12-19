# Output shapes, against the same names and value shapes as terraform-azurerm-app-service-environment,
# so a caller can switch module source without changing how it reads them. The responses are mocked
# with the fields azurerm reads into its computed attributes.

mock_provider "azapi" {
  override_during = plan

  mock_resource "azapi_resource" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Web/hostingEnvironments/ase-ldo-uks-tst-001"
      identity = {
        principal_id = "11111111-1111-1111-1111-111111111111"
        tenant_id    = "22222222-2222-2222-2222-222222222222"
      }
    }
  }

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

run "outputs_match_the_azurerm_module" {
  command = apply

  override_resource {
    target = azapi_resource.this["ase-ldo-uks-tst-001"]
    values = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Web/hostingEnvironments/ase-ldo-uks-tst-001"
      output = {
        properties = {
          dnsSuffix                 = "ase-ldo-uks-tst-001.appserviceenvironment.net"
          internalLoadBalancingMode = "Web, Publishing"
          ipsslAddressCount         = 0
          multiSize                 = "Standard_D2d_v4"
          zoneRedundant             = false
        }
      }
      identity = {
        principal_id = "11111111-1111-1111-1111-111111111111"
        tenant_id    = "22222222-2222-2222-2222-222222222222"
      }
    }
  }

  override_resource {
    target = azapi_update_resource.networking["ase-ldo-uks-tst-001"]
    values = {
      output = {
        properties = {
          externalInboundIpAddresses = []
          internalInboundIpAddresses = ["10.20.0.11"]
          linuxOutboundIpAddresses   = ["20.0.0.1", "20.0.0.2"]
          windowsOutboundIpAddresses = ["20.0.0.3"]
        }
      }
    }
  }

  override_data {
    target = data.azapi_resource_list.inbound_network_dependencies["ase-ldo-uks-tst-001"]
    values = {
      output = {
        value = [
          {
            description = "App Service management"
            endpoints   = ["13.66.140.0/32", "13.67.8.32/32"]
            ports       = ["454", "455"]
          },
          {
            description = "Load balancer"
            endpoints   = ["AzureLoadBalancer"]
            ports       = ["80"]
          },
        ]
      }
    }
  }

  assert {
    condition = output.app_service_environments["ase-ldo-uks-tst-001"] == {
      id                           = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Web/hostingEnvironments/ase-ldo-uks-tst-001"
      name                         = "ase-ldo-uks-tst-001"
      location                     = "uksouth"
      dns_suffix                   = "ase-ldo-uks-tst-001.appserviceenvironment.net"
      pricing_tier                 = "Standard_D2d_v4"
      internal_load_balancing_mode = "Web, Publishing"
      zone_redundant               = false
    }
    error_message = "app_service_environments should carry the same attributes as the azurerm module's."
  }

  assert {
    condition = output.app_service_environment_ids_zipmap["ase-ldo-uks-tst-001"] == {
      name = "ase-ldo-uks-tst-001"
      id   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Web/hostingEnvironments/ase-ldo-uks-tst-001"
    }
    error_message = "app_service_environment_ids_zipmap should map each name to its name and id."
  }

  assert {
    condition = (
      output.dns_suffixes["ase-ldo-uks-tst-001"] == "ase-ldo-uks-tst-001.appserviceenvironment.net" &&
      output.pricing_tiers["ase-ldo-uks-tst-001"] == "Standard_D2d_v4" &&
      output.ip_ssl_address_counts["ase-ldo-uks-tst-001"] == 0 &&
      output.locations["ase-ldo-uks-tst-001"] == "uksouth" &&
      output.ids["ase-ldo-uks-tst-001"] == output.app_service_environments["ase-ldo-uks-tst-001"].id
    )
    error_message = "The per-attribute maps should be read from the ASE's response."
  }

  assert {
    condition = (
      output.internal_inbound_ip_addresses["ase-ldo-uks-tst-001"] == tolist(["10.20.0.11"]) &&
      output.external_inbound_ip_addresses["ase-ldo-uks-tst-001"] == tolist([]) &&
      output.linux_outbound_ip_addresses["ase-ldo-uks-tst-001"] == tolist(["20.0.0.1", "20.0.0.2"]) &&
      output.windows_outbound_ip_addresses["ase-ldo-uks-tst-001"] == tolist(["20.0.0.3"])
    )
    error_message = "The IP address maps should be lists read from the networking configuration."
  }

  assert {
    condition = (
      length(output.inbound_network_dependencies["ase-ldo-uks-tst-001"]) == 2 &&
      output.inbound_network_dependencies["ase-ldo-uks-tst-001"][0].description == "App Service management" &&
      output.inbound_network_dependencies["ase-ldo-uks-tst-001"][0].ip_addresses == tolist(["13.66.140.0/32", "13.67.8.32/32"]) &&
      output.inbound_network_dependencies["ase-ldo-uks-tst-001"][0].ports == tolist(["454", "455"])
    )
    error_message = "inbound_network_dependencies should be a list of { description, ip_addresses, ports }, as azurerm gives."
  }

  assert {
    condition     = output.identity_principal_ids["ase-ldo-uks-tst-001"] == "11111111-1111-1111-1111-111111111111"
    error_message = "identity_principal_ids should map each name to its system-assigned principal id."
  }
}

run "outputs_survive_a_sparse_response" {
  command = apply

  # A response without the networking IPs or inbound dependencies still gives empty lists, as
  # azurerm does, rather than an error. A second environment, so it is created in this run.
  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-005" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-005"
      }
    }
  }

  override_resource {
    target = azapi_update_resource.networking["ase-ldo-uks-tst-005"]
    values = {
      output = {}
    }
  }

  override_data {
    target = data.azapi_resource_list.inbound_network_dependencies["ase-ldo-uks-tst-005"]
    values = {
      output = {}
    }
  }

  assert {
    condition = (
      output.internal_inbound_ip_addresses["ase-ldo-uks-tst-005"] == tolist([]) &&
      output.windows_outbound_ip_addresses["ase-ldo-uks-tst-005"] == tolist([]) &&
      length(output.inbound_network_dependencies["ase-ldo-uks-tst-005"]) == 0 &&
      output.dns_suffixes["ase-ldo-uks-tst-005"] == null
    )
    error_message = "Missing response fields should give empty lists (and null for scalars)."
  }
}

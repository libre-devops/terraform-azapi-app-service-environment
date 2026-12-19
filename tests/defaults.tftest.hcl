# Plan-time tests for the module. The azapi provider is mocked, so no credentials and no cloud
# calls are needed:
#   terraform init -backend=false && terraform test
#
# A mocked provider still runs azapi's own configuration validation (resource ids, and the embedded
# schema when schema_validation_enabled is true), so the mocked ASE id is a real-looking id and the
# virtual network read returns a region. The mocked values are used at plan too, so the networking
# configuration and the inbound dependencies list see the ASE id.

mock_provider "azapi" {
  override_during = plan

  mock_resource "azapi_resource" {
    defaults = {
      id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Web/hostingEnvironments/ase-ldo-uks-tst-001"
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

run "creates_internal_ase_by_default" {
  command = plan

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.internalLoadBalancingMode == "Web, Publishing"
    error_message = "The ASE should default to the internal (ILB) load balancing mode."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.zoneRedundant == false
    error_message = "zone_redundant should default to false."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].body.kind == "ASEV3"
    error_message = "The ASE should be created with kind ASEV3, as azurerm sends it."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.dedicatedHostCount == 0
    error_message = "dedicatedHostCount should be sent as 0 without dedicated hosts, as azurerm sends it."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.virtualNetwork.id == var.app_service_environments["ase-ldo-uks-tst-001"].subnet_id
    error_message = "The ASE should be placed on the given subnet."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].parent_id == var.resource_group_id
    error_message = "The ASE should be created in the resource group passed by id."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].type == "Microsoft.Web/hostingEnvironments@2022-03-01"
    error_message = "The ASE should use the default api-version, 2022-03-01."
  }

  assert {
    condition     = output.resource_group_name == "rg-ldo-uks-tst-001"
    error_message = "resource_group_name should be parsed from resource_group_id."
  }

  assert {
    condition     = output.subscription_id == "00000000-0000-0000-0000-000000000000"
    error_message = "subscription_id should be parsed from resource_group_id."
  }

  assert {
    condition = (
      length(azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.clusterSettings) == 1 &&
      anytrue([for s in azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.clusterSettings : s.name == "InternalEncryption" && s.value == "true"])
    )
    error_message = "Internal encryption should be on by default, and be the only cluster setting."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].schema_validation_enabled == false
    error_message = "Schema validation should be off by default (azapi's schema has no identity on an ASE)."
  }
}

run "reads_the_region_from_the_virtual_network" {
  command = plan

  assert {
    condition     = data.azapi_resource.virtual_network["ase-ldo-uks-tst-001"].resource_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001"
    error_message = "The region should be read from the subnet's virtual network, as azurerm does."
  }

  assert {
    condition     = data.azapi_resource.virtual_network["ase-ldo-uks-tst-001"].type == "Microsoft.Network/virtualNetworks@2025-07-01"
    error_message = "The virtual network should be read with the default api-version, 2025-07-01."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].location == "uksouth"
    error_message = "The ASE should take its region from the virtual network."
  }
}

run "internal_encryption_can_be_left_off" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-001" = {
        subnet_id                   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        internal_encryption_enabled = false
      }
    }
  }

  assert {
    condition     = length(azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.clusterSettings) == 0
    error_message = "internal_encryption_enabled = false should leave the InternalEncryption setting out."
  }
}

run "caller_internal_encryption_setting_wins" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-001" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        cluster_settings = {
          "DisableTls1.0"      = "1"
          "InternalEncryption" = "false"
        }
      }
    }
  }

  assert {
    condition = (
      length(azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.clusterSettings) == 2 &&
      anytrue([for s in azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.clusterSettings : s.name == "InternalEncryption" && s.value == "false"])
    )
    error_message = "A caller's InternalEncryption cluster setting should win over the default."
  }
}

run "caller_internal_encryption_setting_wins_when_opted_out" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-001" = {
        subnet_id                   = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        internal_encryption_enabled = false
        cluster_settings = {
          "InternalEncryption" = "true"
        }
      }
    }
  }

  assert {
    condition = (
      length(azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.clusterSettings) == 1 &&
      anytrue([for s in azapi_resource.this["ase-ldo-uks-tst-001"].body.properties.clusterSettings : s.name == "InternalEncryption" && s.value == "true"])
    )
    error_message = "An InternalEncryption entry in cluster_settings should win over internal_encryption_enabled = false too."
  }
}

run "limits_the_delete_timeout_by_default" {
  command = plan

  assert {
    condition = alltrue([
      for ase in values(azapi_resource.this) :
      ase.timeouts.delete == "90m" &&
      ase.timeouts.create == "6h" &&
      ase.timeouts.read == "5m" &&
      ase.timeouts.update == "6h"
    ])
    error_message = "Delete should wait 90 minutes by default, and create and update keep azurerm's 6 hours (azapi's own default is 30 minutes)."
  }
}

run "can_use_the_azurerm_delete_timeout_per_ase" {
  command = plan

  variables {
    app_service_environments = merge(var.app_service_environments, {
      "ase-ldo-uks-tst-002" = {
        subnet_id            = "${var.app_service_environments["ase-ldo-uks-tst-001"].subnet_id}-second"
        limit_delete_timeout = false
      }
    })
  }

  assert {
    condition = (
      azapi_resource.this["ase-ldo-uks-tst-001"].timeouts.delete == "90m" &&
      azapi_resource.this["ase-ldo-uks-tst-002"].timeouts.delete == "6h"
    )
    error_message = "Only the environment that opted out should wait the azurerm provider's 6 hours."
  }
}

run "deletes_as_azurerm_does" {
  command = plan

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].delete_query_parameters == tomap({ forceDelete = tolist(["false"]) })
    error_message = "The DELETE should send forceDelete=false, as azurerm does."
  }
}

run "renders_cluster_settings_and_options" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-002" = {
        subnet_id                              = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        allow_new_private_endpoint_connections = true
        zone_redundant                         = true
        cluster_settings = {
          "DisableTls1.0"      = "1"
          "InternalEncryption" = "true"
        }
      }
    }
  }

  assert {
    condition     = length(azapi_resource.this["ase-ldo-uks-tst-002"].body.properties.clusterSettings) == 2
    error_message = "Cluster settings should be rendered from the map."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-002"].body.properties.zoneRedundant == true
    error_message = "zone_redundant should pass through."
  }

  assert {
    condition     = azapi_update_resource.networking["ase-ldo-uks-tst-002"].body.properties.allowNewPrivateEndpointConnections == true
    error_message = "allow_new_private_endpoint_connections should be set through the networking configuration."
  }
}

run "sets_the_networking_configuration" {
  command = plan

  assert {
    condition = (
      azapi_update_resource.networking["ase-ldo-uks-tst-001"].type == "Microsoft.Web/hostingEnvironments/configurations@2022-03-01" &&
      azapi_update_resource.networking["ase-ldo-uks-tst-001"].name == "networking"
    )
    error_message = "The networking configuration should be updated at configurations/networking."
  }

  assert {
    condition     = azapi_update_resource.networking["ase-ldo-uks-tst-001"].parent_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Web/hostingEnvironments/ase-ldo-uks-tst-001"
    error_message = "The networking configuration should belong to the ASE."
  }

  assert {
    condition = (
      azapi_update_resource.networking["ase-ldo-uks-tst-001"].body.properties.allowNewPrivateEndpointConnections == false &&
      azapi_update_resource.networking["ase-ldo-uks-tst-001"].body.properties.remoteDebugEnabled == false &&
      length(keys(azapi_update_resource.networking["ase-ldo-uks-tst-001"].body.properties)) == 2
    )
    error_message = "The networking configuration should send only the two settings azurerm sends, both off by default."
  }

  assert {
    condition = (
      data.azapi_resource_list.inbound_network_dependencies["ase-ldo-uks-tst-001"].type == "Microsoft.Web/hostingEnvironments/inboundNetworkDependenciesEndpoints@2022-03-01" &&
      data.azapi_resource_list.inbound_network_dependencies["ase-ldo-uks-tst-001"].parent_id == azapi_resource.this["ase-ldo-uks-tst-001"].id
    )
    error_message = "The inbound network dependencies should be listed from the ASE."
  }
}

run "remote_debugging_passes_through" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-001" = {
        subnet_id                = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        remote_debugging_enabled = true
      }
    }
  }

  assert {
    condition     = azapi_update_resource.networking["ase-ldo-uks-tst-001"].body.properties.remoteDebugEnabled == true
    error_message = "remote_debugging_enabled should be set through the networking configuration."
  }
}

run "renders_dedicated_hosts" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-003" = {
        subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        dedicated_host_count = 2
      }
    }
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-003"].body.properties.dedicatedHostCount == 2
    error_message = "dedicated_host_count should pass through."
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-003"].body.properties.zoneRedundant == false
    error_message = "A dedicated-host ASE should be sent with zoneRedundant false, as azurerm sends it."
  }
}

run "replaces_on_create_time_settings_only" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-001" = {
        subnet_id = "/SUBSCRIPTIONS/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/SNET-ASE-VNET-LDO-UKS-TST-001"
      }
    }
  }

  assert {
    condition = (
      azapi_resource.this["ase-ldo-uks-tst-001"].replace_triggers_external_values.subnet_id == "/subscriptions/00000000-0000-0000-0000-000000000000/resourcegroups/rg-ldo-uks-tst-001/providers/microsoft.network/virtualnetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001" &&
      azapi_resource.this["ase-ldo-uks-tst-001"].replace_triggers_external_values.internal_load_balancing_mode == "Web, Publishing" &&
      azapi_resource.this["ase-ldo-uks-tst-001"].replace_triggers_external_values.zone_redundant == false &&
      azapi_resource.this["ase-ldo-uks-tst-001"].replace_triggers_external_values.dedicated_host_count == null &&
      length(keys(azapi_resource.this["ase-ldo-uks-tst-001"].replace_triggers_external_values)) == 4
    )
    error_message = "A new ASE should be forced only by the subnet (compared without case), the load balancing mode, zone redundancy and the dedicated host count."
  }
}

run "identity_defaults_to_system_assigned" {
  command = plan

  assert {
    condition = (
      length(azapi_resource.this["ase-ldo-uks-tst-001"].identity) == 1 &&
      azapi_resource.this["ase-ldo-uks-tst-001"].identity[0].type == "SystemAssigned" &&
      azapi_resource.this["ase-ldo-uks-tst-001"].identity[0].identity_ids == null
    )
    error_message = "An ASE with no identity set should get a system-assigned identity."
  }
}

run "identity_none_is_sent_as_none" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-001" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        identity  = { type = "None" }
      }
    }
  }

  assert {
    condition = (
      length(azapi_resource.this["ase-ldo-uks-tst-001"].identity) == 1 &&
      azapi_resource.this["ase-ldo-uks-tst-001"].identity[0].type == "None" &&
      azapi_resource.this["ase-ldo-uks-tst-001"].identity[0].identity_ids == null
    )
    error_message = "With schema validation off, identity = { type = \"None\" } should be sent as type None, so ARM removes an identity the ASE has."
  }

  assert {
    condition     = output.identity_principal_ids["ase-ldo-uks-tst-001"] == null
    error_message = "An ASE with identity None should have a null principal id."
  }
}

run "identity_user_assigned_passes_through" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-001" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        identity = {
          type         = "UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uid-ldo-uks-tst-001"]
        }
      }
    }
  }

  assert {
    condition = (
      azapi_resource.this["ase-ldo-uks-tst-001"].identity[0].type == "UserAssigned" &&
      azapi_resource.this["ase-ldo-uks-tst-001"].identity[0].identity_ids == tolist(["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uid-ldo-uks-tst-001"])
    )
    error_message = "A UserAssigned identity should pass through with its identity_ids."
  }
}

run "identity_system_and_user_assigned_passes_through" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-001" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        identity = {
          type         = "SystemAssigned, UserAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uid-ldo-uks-tst-001"]
        }
      }
    }
  }

  assert {
    condition = (
      azapi_resource.this["ase-ldo-uks-tst-001"].identity[0].type == "SystemAssigned, UserAssigned" &&
      length(azapi_resource.this["ase-ldo-uks-tst-001"].identity[0].identity_ids) == 1
    )
    error_message = "A \"SystemAssigned, UserAssigned\" identity should pass through with its identity_ids."
  }
}

run "schema_validation_works_without_an_identity" {
  command = plan

  # With validation on, the mocked provider still checks the body against azapi's embedded
  # 2022-03-01 schema, so this also proves the body the module sends is valid for it.
  variables {
    schema_validation_enabled = true
    app_service_environments = {
      "ase-ldo-uks-tst-001" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        identity  = { type = "None" }
        cluster_settings = {
          "DisableTls1.0" = "1"
        }
        dedicated_host_count = 2
      }
    }
  }

  assert {
    condition     = azapi_resource.this["ase-ldo-uks-tst-001"].schema_validation_enabled == true
    error_message = "schema_validation_enabled should pass through."
  }

  assert {
    condition     = length(azapi_resource.this["ase-ldo-uks-tst-001"].identity) == 0
    error_message = "With schema validation on, identity None should leave the identity block out: azapi's embedded schema has no identity for this type."
  }

  assert {
    condition     = output.identity_principal_ids["ase-ldo-uks-tst-001"] == null
    error_message = "An ASE with identity None should have a null principal id."
  }
}

run "api_versions_pass_through" {
  command = plan

  variables {
    app_service_environment_api_version  = "2025-03-01"
    networking_configuration_api_version = "2024-11-01"
    virtual_network_api_version          = "2024-05-01"
  }

  assert {
    condition = (
      azapi_resource.this["ase-ldo-uks-tst-001"].type == "Microsoft.Web/hostingEnvironments@2025-03-01" &&
      azapi_update_resource.networking["ase-ldo-uks-tst-001"].type == "Microsoft.Web/hostingEnvironments/configurations@2024-11-01" &&
      data.azapi_resource.virtual_network["ase-ldo-uks-tst-001"].type == "Microsoft.Network/virtualNetworks@2024-05-01" &&
      data.azapi_resource_list.inbound_network_dependencies["ase-ldo-uks-tst-001"].type == "Microsoft.Web/hostingEnvironments/inboundNetworkDependenciesEndpoints@2025-03-01"
    )
    error_message = "Each api-version variable should reach its resource type."
  }
}

run "rejects_schema_validation_with_an_identity" {
  command = plan

  variables {
    schema_validation_enabled = true
  }

  expect_failures = [var.schema_validation_enabled]
}

run "rejects_invalid_api_version" {
  command = plan

  variables {
    app_service_environment_api_version = "latest"
  }

  expect_failures = [var.app_service_environment_api_version]
}

run "rejects_invalid_identity_type" {
  command = plan

  variables {
    app_service_environments = {
      "bad" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        identity  = { type = "Managed" }
      }
    }
  }

  expect_failures = [var.app_service_environments]
}

run "rejects_user_assigned_without_identity_ids" {
  command = plan

  variables {
    app_service_environments = {
      "bad" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        identity  = { type = "UserAssigned" }
      }
    }
  }

  expect_failures = [var.app_service_environments]
}

run "rejects_identity_ids_without_user_assigned" {
  command = plan

  variables {
    app_service_environments = {
      "bad" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        identity = {
          type         = "SystemAssigned"
          identity_ids = ["/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.ManagedIdentity/userAssignedIdentities/uid-ldo-uks-tst-001"]
        }
      }
    }
  }

  expect_failures = [var.app_service_environments]
}

run "rejects_non_subnet_id" {
  command = plan

  variables {
    app_service_environments = {
      "bad" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001"
      }
    }
  }

  expect_failures = [var.app_service_environments]
}

run "rejects_non_resource_group_id" {
  command = plan

  variables {
    resource_group_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001"
  }

  expect_failures = [var.resource_group_id]
}

run "rejects_duplicate_subnets" {
  command = plan

  variables {
    app_service_environments = {
      "ase-one" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
      }
      "ase-two" = {
        subnet_id = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/SNET-ASE-VNET-LDO-UKS-TST-001"
      }
    }
  }

  expect_failures = [var.app_service_environments]
}

run "rejects_invalid_load_balancing_mode" {
  command = plan

  variables {
    app_service_environments = {
      "bad" = {
        subnet_id                    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        internal_load_balancing_mode = "Publishing"
      }
    }
  }

  expect_failures = [var.app_service_environments]
}

run "rejects_invalid_dedicated_host_count" {
  command = plan

  variables {
    app_service_environments = {
      "bad" = {
        subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        dedicated_host_count = 5
      }
    }
  }

  expect_failures = [var.app_service_environments]
}

run "rejects_zone_redundant_dedicated_hosts" {
  command = plan

  variables {
    app_service_environments = {
      "bad" = {
        subnet_id            = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        zone_redundant       = true
        dedicated_host_count = 2
      }
    }
  }

  expect_failures = [var.app_service_environments]
}

run "warns_on_external_ase" {
  command = plan

  variables {
    app_service_environments = {
      "ase-ldo-uks-tst-004" = {
        subnet_id                    = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-ldo-uks-tst-001/providers/Microsoft.Network/virtualNetworks/vnet-ldo-uks-tst-001/subnets/snet-ase-vnet-ldo-uks-tst-001"
        internal_load_balancing_mode = "None"
      }
    }
  }

  expect_failures = [check.prefer_internal_load_balancing]
}

run "warns_when_empty" {
  command = plan

  variables {
    app_service_environments = {}
  }

  expect_failures = [check.has_environments]
}

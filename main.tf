# App Service Environment v3 instances keyed by name, through azapi. The azapi sister of
# terraform-azurerm-app-service-environment, with the same inputs and outputs, for two gaps in
# azurerm_app_service_environment_v3 (azurerm 5.16.0): it has no identity block, although Azure
# accepts a managed identity on an ASE, and its delete can hang for the whole delete timeout. The
# delete's operation URL sits under the ASE, so once the ASE is gone it answers 404; azurerm's
# poller keeps polling a 404, azapi's ends the delete there (see the README's Delete behaviour).
# The resource group is passed by id. The ASE takes its region from the delegated
# subnet's virtual network, as azurerm does, so there is no location input. An ASEv3 is a large,
# slow, billable resource: treat every instance as a deliberate decision.
#
# This file mirrors every ARM call azurerm makes for the resource:
#   create: GET the subnet's virtual network for its region, PUT the ASE (kind ASEV3) and poll it,
#           then PUT its networking configuration (azurerm sends that only after the create).
#   read:   GET the ASE, GET its networking configuration, GET its inbound network dependencies.
#   update: PUT the ASE, then PUT its networking configuration.
#   delete: DELETE the ASE with forceDelete=false and poll it.
locals {
  rg                  = provider::azapi::parse_resource_id("Microsoft.Resources/resourceGroups", var.resource_group_id)
  resource_group_name = local.rg.name

  # The virtual network that holds each ASE's subnet, read only for its region.
  virtual_network_ids = {
    for k, v in var.app_service_environments : k => provider::azapi::parse_resource_id("Microsoft.Network/virtualNetworks/subnets", v.subnet_id).parent_id
  }

  # Internal encryption on by default (Learn: it "encrypts internal network traffic in your App
  # Service Environment between the front ends and workers, encrypts the pagefile and also encrypts
  # the worker disks"). internal_encryption_enabled = false leaves it out, and the caller's own
  # cluster_settings win over the default.
  cluster_settings = {
    for k, v in var.app_service_environments : k => merge(
      v.internal_encryption_enabled ? { InternalEncryption = "true" } : {},
      v.cluster_settings,
    )
  }

  # System-assigned unless the caller says otherwise. identity = { type = "None" } is sent as type
  # None, because ARM keeps an identity the ASE already has when a PUT leaves the identity property
  # out. The one exception is schema validation on: azapi's embedded schema has no identity for this
  # type, so there the block is left out (and validation allows that only when every environment
  # sets None).
  identities = {
    for k, v in var.app_service_environments : k => (
      v.identity == null ? { type = "SystemAssigned", identity_ids = null } :
      v.identity.type == "None" && var.schema_validation_enabled ? null : v.identity
    )
  }
}

# azurerm reads the region from the subnet's virtual network before it creates the ASE; this is the
# same GET. Only the location attribute is used, so no response body is kept in state.
data "azapi_resource" "virtual_network" {
  for_each = var.app_service_environments

  type                   = "Microsoft.Network/virtualNetworks@${var.virtual_network_api_version}"
  resource_id            = local.virtual_network_ids[each.key]
  response_export_values = []
}

resource "azapi_resource" "this" {
  for_each = var.app_service_environments

  type      = "Microsoft.Web/hostingEnvironments@${var.app_service_environment_api_version}"
  name      = each.key
  parent_id = var.resource_group_id
  location  = data.azapi_resource.virtual_network[each.key].location
  tags      = var.tags

  # The same body azurerm sends on create, dedicatedHostCount 0 included when no dedicated hosts
  # are wanted (azurerm, Learn's template and Microsoft's verified module all send it).
  body = {
    kind = "ASEV3"
    properties = {
      clusterSettings           = [for name, value in local.cluster_settings[each.key] : { name = name, value = value }]
      dedicatedHostCount        = coalesce(each.value.dedicated_host_count, 0)
      internalLoadBalancingMode = each.value.internal_load_balancing_mode
      virtualNetwork            = { id = each.value.subnet_id }
      zoneRedundant             = each.value.zone_redundant
    }
  }

  # azapi sends the identity block in the PUT body as it is (it strips nothing from an
  # azapi_resource body), and reads the principal id back from the GET. Schema validation has to
  # be off for it: see schema_validation_enabled. The block is absent only for None with schema
  # validation on.
  dynamic "identity" {
    for_each = local.identities[each.key] == null ? [] : [local.identities[each.key]]
    content {
      type         = identity.value.type
      identity_ids = identity.value.identity_ids
    }
  }

  schema_validation_enabled = var.schema_validation_enabled

  # Read back what the outputs need: azurerm exposes these as computed attributes.
  response_export_values = [
    "properties.dnsSuffix",
    "properties.internalLoadBalancingMode",
    "properties.ipsslAddressCount",
    "properties.multiSize",
    "properties.zoneRedundant",
  ]

  # azurerm's DELETE sends forceDelete=false; azapi sends no query parameters of its own.
  delete_query_parameters = {
    forceDelete = ["false"]
  }

  # azurerm forces a new ASE when the subnet, load balancing mode, zone redundancy or dedicated
  # host count changes, because Azure sets them only when the ASE is created. These are the inputs, not
  # the response, so a value Azure returns in another shape (or casing) never replaces an ASE, and
  # the subnet id is compared without case, as ARM compares ids. azapi replaces only when both the
  # old and the new value are set, so the first plan after a move from azurerm (no old value)
  # records them without a replacement.
  replace_triggers_external_values = {
    subnet_id                    = lower(each.value.subnet_id)
    internal_load_balancing_mode = each.value.internal_load_balancing_mode
    zone_redundant               = each.value.zone_redundant
    dedicated_host_count         = each.value.dedicated_host_count
  }

  # azapi's own defaults are 30 minutes for create, update and delete. An ASE create takes about an
  # hour by Learn's account (several when zone redundant), so create and update get azurerm's
  # 6 hours. Delete gets 90 minutes, as the azurerm module sets, or azurerm's 6 hours with
  # limit_delete_timeout = false. azapi's poller does not need it to end a finished delete (a 404
  # from the operation URL ends it), so here it only bounds a delete Azure is still running; the
  # measured deletes took 8 to 9 minutes, and 30 minutes would leave little room for a slow one.
  # Read keeps 5 minutes, the default of both providers.
  timeouts {
    create = "6h"
    read   = "5m"
    update = "6h"
    delete = each.value.limit_delete_timeout ? "90m" : "6h"
  }

  lifecycle {
    # The region is read from the virtual network when the ASE is created. Afterwards it is taken
    # from state: azapi replaces a resource whose planned location is unknown, which a deferred
    # read of the virtual network (a depends_on on the module call, say) would otherwise cause.
    # A subnet in another region is a new subnet_id, which forces a new ASE on its own, and a
    # replacement plans with the virtual network's region again.
    ignore_changes = [location]
  }
}

# azurerm sets allow_new_private_endpoint_connections and remote debugging through the ASE's
# networking configuration after every create and update, because Azure does not take them in the
# ASE body. The configuration always exists once the ASE does, so it is updated, never created:
# azapi_update_resource GETs it, merges these two properties in, and PUTs it back, so ftpEnabled
# and inboundIpAddressOverride keep whatever Azure holds. Destroying it changes nothing in Azure.
# azurerm also waits, polling every 10 seconds, until the GET returns the values it sent; azapi has
# no such wait, so a value Azure applies a little later shows at the next refresh.
resource "azapi_update_resource" "networking" {
  for_each = var.app_service_environments

  type      = "Microsoft.Web/hostingEnvironments/configurations@${var.networking_configuration_api_version}"
  name      = "networking"
  parent_id = azapi_resource.this[each.key].id

  body = {
    properties = {
      allowNewPrivateEndpointConnections = each.value.allow_new_private_endpoint_connections
      remoteDebugEnabled                 = each.value.remote_debugging_enabled
    }
  }

  response_export_values = [
    "properties.externalInboundIpAddresses",
    "properties.internalInboundIpAddresses",
    "properties.linuxOutboundIpAddresses",
    "properties.windowsOutboundIpAddresses",
  ]

  # azapi's defaults, written out: the networking PUT is not a long-running operation.
  timeouts {
    create = "30m"
    read   = "5m"
    update = "30m"
    delete = "30m"
  }
}

# The inbound network dependencies azurerm reads on every refresh, for building NSG rules. A list
# call that follows nextLink, as azurerm's does.
data "azapi_resource_list" "inbound_network_dependencies" {
  for_each = var.app_service_environments

  type                   = "Microsoft.Web/hostingEnvironments/inboundNetworkDependenciesEndpoints@${var.app_service_environment_api_version}"
  parent_id              = azapi_resource.this[each.key].id
  response_export_values = ["value"]
}

output "app_service_environment_ids_zipmap" {
  description = "Map of ASE name to an object of its name and resource id, for easy composition."
  value       = { for k, v in azapi_resource.this : k => { name = v.name, id = v.id } }
}

output "app_service_environments" {
  description = "Map of ASE name to its useful attributes."
  value = {
    for k, v in azapi_resource.this : k => {
      id                           = v.id
      name                         = v.name
      location                     = v.location
      dns_suffix                   = try(v.output.properties.dnsSuffix, null)
      pricing_tier                 = try(v.output.properties.multiSize, null)
      internal_load_balancing_mode = try(v.output.properties.internalLoadBalancingMode, var.app_service_environments[k].internal_load_balancing_mode)
      zone_redundant               = try(v.output.properties.zoneRedundant, var.app_service_environments[k].zone_redundant)
    }
  }
}

output "dns_suffixes" {
  description = "Map of ASE name to its DNS suffix (<name>.appserviceenvironment.net for an internal ASE)."
  value       = { for k, v in azapi_resource.this : k => try(v.output.properties.dnsSuffix, null) }
}

output "external_inbound_ip_addresses" {
  description = "Map of ASE name to its external inbound IP addresses (external ASEs)."
  value       = { for k, v in azapi_update_resource.networking : k => tolist(try(v.output.properties.externalInboundIpAddresses, [])) }
}

output "identity_principal_ids" {
  description = "Map of ASE name to the principal id of its system-assigned identity (null where it has none: identity None or UserAssigned only)."
  value       = { for k, v in azapi_resource.this : k => try(v.identity[0].principal_id, null) }
}

output "ids" {
  description = "Map of ASE name to resource id."
  value       = { for k, v in azapi_resource.this : k => v.id }
}

output "inbound_network_dependencies" {
  description = "Map of ASE name to its inbound network dependencies (description, addresses, ports), for building NSG rules."
  value = {
    for k, v in data.azapi_resource_list.inbound_network_dependencies : k => [
      for d in try(v.output.value, []) : {
        description  = try(d.description, null)
        ip_addresses = tolist(try(d.endpoints, []))
        ports        = tolist(try(d.ports, []))
      }
    ]
  }
}

output "internal_inbound_ip_addresses" {
  description = "Map of ASE name to its internal (ILB) inbound IP addresses; point the private DNS zone records here."
  value       = { for k, v in azapi_update_resource.networking : k => tolist(try(v.output.properties.internalInboundIpAddresses, [])) }
}

output "ip_ssl_address_counts" {
  description = "Map of ASE name to the number of IP SSL addresses reserved for it."
  value       = { for k, v in azapi_resource.this : k => try(v.output.properties.ipsslAddressCount, null) }
}

output "linux_outbound_ip_addresses" {
  description = "Map of ASE name to the outbound IP addresses of its Linux workers."
  value       = { for k, v in azapi_update_resource.networking : k => tolist(try(v.output.properties.linuxOutboundIpAddresses, [])) }
}

output "locations" {
  description = "Map of ASE name to the region it landed in (derived from the subnet's virtual network)."
  value       = { for k, v in azapi_resource.this : k => v.location }
}

output "pricing_tiers" {
  description = "Map of ASE name to its pricing tier (Isolated v2)."
  value       = { for k, v in azapi_resource.this : k => try(v.output.properties.multiSize, null) }
}

output "resource_group_name" {
  description = "Resource group name parsed from resource_group_id."
  value       = local.resource_group_name
}

output "subscription_id" {
  description = "Subscription id parsed from resource_group_id."
  value       = local.rg.subscription_id
}

output "windows_outbound_ip_addresses" {
  description = "Map of ASE name to the outbound IP addresses of its Windows workers."
  value       = { for k, v in azapi_update_resource.networking : k => tolist(try(v.output.properties.windowsOutboundIpAddresses, [])) }
}

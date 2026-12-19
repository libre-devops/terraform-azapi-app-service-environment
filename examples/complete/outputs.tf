output "app_service_environment_ids_zipmap" {
  description = "Map of ASE name to its name and resource id."
  value       = module.app_service_environment.app_service_environment_ids_zipmap
}

output "dns_suffixes" {
  description = "The DNS suffixes of the App Service Environments."
  value       = module.app_service_environment.dns_suffixes
}

output "identity_principal_ids" {
  description = "Map of ASE name to the principal id of its system-assigned identity."
  value       = module.app_service_environment.identity_principal_ids
}

output "internal_inbound_ip_addresses" {
  description = "The internal (ILB) inbound IP addresses the private DNS records point at."
  value       = module.app_service_environment.internal_inbound_ip_addresses
}

output "pricing_tiers" {
  description = "The pricing tiers of the App Service Environments."
  value       = module.app_service_environment.pricing_tiers
}

output "private_dns_zone_ids" {
  description = "The id of the ASE private DNS zone."
  value       = module.private_dns_zone.private_dns_zone_ids
}

output "tags" {
  description = "The tags applied to the resources."
  value       = module.tags.tags
}

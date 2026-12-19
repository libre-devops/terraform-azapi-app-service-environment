output "app_service_environment_ids" {
  description = "The ids of the App Service Environments."
  value       = module.app_service_environment.ids
}

output "dns_suffixes" {
  description = "The DNS suffixes of the App Service Environments."
  value       = module.app_service_environment.dns_suffixes
}

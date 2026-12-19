variable "app_service_environment_api_version" {
  description = <<-EOT
    api-version for Microsoft.Web/hostingEnvironments: the environment's PUT, GET and DELETE, and the
    list of its inbound network dependencies. Defaults to 2022-03-01, the version Microsoft Learn's
    custom domain suffix template uses to give an ASE a managed identity. No version of the API spec
    declares identity on an ASE, so every version is sent with schema validation off by default (see
    schema_validation_enabled). Every version from 2022-03-01 to 2025-03-01 in azapi's embedded
    schema has the same writable properties.
  EOT
  type        = string
  default     = "2022-03-01"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.app_service_environment_api_version))
    error_message = "app_service_environment_api_version must be an Azure api-version such as 2022-03-01."
  }
}

variable "app_service_environments" {
  description = <<-EOT
    App Service Environment v3 instances to create, keyed by ASE name. Each needs a subnet_id
    delegated to Microsoft.Web/hostingEnvironments (a /24 is recommended); one ASE per subnet, and
    the subnet cannot host anything else. The ASE's region comes from the subnet's virtual network.

    Secure defaults: internal_load_balancing_mode "Web, Publishing" (an internal ASE on an ILB;
    consumers wire the <ase>.appserviceenvironment.net private DNS zone to the internal inbound IP,
    as the complete example shows). Set it to "None" for an external, internet-facing ASE.
    cluster_settings is a map of setting name to value (for example DisableTls1.0 = "1").
    Internal encryption is on by default: the module adds InternalEncryption = "true", which
    encrypts traffic between the front ends and workers, the pagefile and the worker disks. Set
    internal_encryption_enabled = false to leave it out; an InternalEncryption entry in
    cluster_settings wins over both. Turning it on for an existing ASE leaves the ASE unstable for
    hours (see the README's Internal encryption section). zone_redundant spreads the ASE across
    availability zones (create-time only); dedicated_host_count deploys onto dedicated hosts (2, and
    incompatible with zone redundancy). Changing subnet_id, zone_redundant, or dedicated_host_count
    forces a new ASE, which is hours of churn: get them right first.

    identity: leave it unset for a system-assigned managed identity, which a custom domain suffix
    needs to read its certificate from Key Vault. { type = "None" } leaves the ASE with no identity;
    UserAssigned or "SystemAssigned, UserAssigned" take identity_ids.

    Terraform waits up to 90 minutes for each ASE deletion. Set limit_delete_timeout = false
    to wait up to 6 hours instead, the azurerm provider's default. A timeout does not cancel the
    Azure operation.
  EOT
  type = map(object({
    subnet_id                              = string
    internal_load_balancing_mode           = optional(string, "Web, Publishing")
    allow_new_private_endpoint_connections = optional(bool, false)
    dedicated_host_count                   = optional(number)
    zone_redundant                         = optional(bool, false)
    remote_debugging_enabled               = optional(bool, false)
    cluster_settings                       = optional(map(string), {})
    limit_delete_timeout                   = optional(bool, true)
    internal_encryption_enabled            = optional(bool, true)

    # Identity. Unset means SystemAssigned; type "None" means no identity.
    identity = optional(object({
      type         = string
      identity_ids = optional(list(string))
    }))
  }))
  default = {}

  validation {
    condition     = alltrue([for v in values(var.app_service_environments) : can(provider::azapi::parse_resource_id("Microsoft.Network/virtualNetworks/subnets", v.subnet_id))])
    error_message = "Each subnet_id must be a subnet id of the form /subscriptions/<sub>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<name>."
  }

  validation {
    condition     = length(values(var.app_service_environments)) == length(distinct([for v in values(var.app_service_environments) : lower(v.subnet_id)]))
    error_message = "Two or more environments target the same subnet. Azure allows one ASE per delegated subnet."
  }

  validation {
    condition     = alltrue([for v in values(var.app_service_environments) : contains(["None", "Web, Publishing"], v.internal_load_balancing_mode)])
    error_message = "internal_load_balancing_mode must be \"Web, Publishing\" (internal ASE) or \"None\" (external ASE)."
  }

  validation {
    condition     = alltrue([for v in values(var.app_service_environments) : v.dedicated_host_count == null ? true : v.dedicated_host_count == 2])
    error_message = "dedicated_host_count must be 2 when set (the only host count Azure supports)."
  }

  validation {
    condition     = alltrue([for v in values(var.app_service_environments) : !(v.zone_redundant && v.dedicated_host_count != null)])
    error_message = "zone_redundant and dedicated_host_count are mutually exclusive on an ASEv3."
  }

  validation {
    condition = alltrue([
      for v in values(var.app_service_environments) :
      v.identity == null || contains(["None", "SystemAssigned", "UserAssigned", "SystemAssigned, UserAssigned"], try(v.identity.type, ""))
    ])
    error_message = "identity.type must be None, SystemAssigned, UserAssigned or \"SystemAssigned, UserAssigned\" (leave identity unset for SystemAssigned)."
  }

  validation {
    condition = alltrue([
      for v in values(var.app_service_environments) : v.identity == null ? true : (
        strcontains(try(v.identity.type, ""), "UserAssigned") ? length(coalesce(try(v.identity.identity_ids, null), [])) > 0 : length(coalesce(try(v.identity.identity_ids, null), [])) == 0
      )
    ])
    error_message = "identity_ids is required for a UserAssigned identity type and not allowed for None or SystemAssigned."
  }
}

variable "networking_configuration_api_version" {
  description = <<-EOT
    api-version for Microsoft.Web/hostingEnvironments/configurations (the environment's networking
    configuration, which holds allow_new_private_endpoint_connections, remote debugging and the
    inbound and outbound IP addresses). Defaults to 2022-03-01, the same version as the
    environment. Keep it to a version in azapi's embedded schema: azapi_update_resource sends only
    the properties that schema knows.
  EOT
  type        = string
  default     = "2022-03-01"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.networking_configuration_api_version))
    error_message = "networking_configuration_api_version must be an Azure api-version such as 2022-03-01."
  }
}

variable "resource_group_id" {
  description = "Resource id of the resource group to create the environments in. The name and subscription are parsed from it (pass the rg module's ids output)."
  type        = string

  validation {
    condition     = can(provider::azapi::parse_resource_id("Microsoft.Resources/resourceGroups", var.resource_group_id))
    error_message = "resource_group_id must be a resource group id of the form /subscriptions/<sub>/resourceGroups/<name>."
  }
}

variable "schema_validation_enabled" {
  description = <<-EOT
    Validate each environment's request against the schema embedded in the azapi provider at plan.
    Off by default, because no version of that schema (or of the Azure REST API spec it is built
    from) declares identity on Microsoft.Web/hostingEnvironments, although Azure accepts one: with
    it on, azapi refuses the request with "`identity` is not expected here". Turn it on only when
    every environment sets identity = { type = "None" } and app_service_environment_api_version is
    a version azapi knows. The networking configuration has no such switch: azapi_update_resource
    does not validate.
  EOT
  type        = bool
  default     = false
  nullable    = false

  validation {
    condition     = !var.schema_validation_enabled || alltrue([for v in values(var.app_service_environments) : try(v.identity.type, "") == "None"])
    error_message = "schema_validation_enabled = true needs identity = { type = \"None\" } on every environment: azapi's embedded schema for Microsoft.Web/hostingEnvironments has no identity, so validation refuses one."
  }
}

variable "tags" {
  description = "Tags applied to the environments."
  type        = map(string)
  default     = {}
}

variable "virtual_network_api_version" {
  description = <<-EOT
    api-version for Microsoft.Network/virtualNetworks, used only to read the region of the virtual
    network that holds each ASE's subnet, as azurerm does. Defaults to 2025-07-01, the version
    azurerm 5.16.0 reads it with.
  EOT
  type        = string
  default     = "2025-07-01"
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}(-preview)?$", var.virtual_network_api_version))
    error_message = "virtual_network_api_version must be an Azure api-version such as 2025-07-01."
  }
}

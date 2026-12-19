<!--
  Header for the complete example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Complete example

Exercises the fuller surface of this module. The environment comes from the Terraform workspace
(`terraform.workspace`), not a variable. Run it with `just e2e complete`, which applies the stack
then always destroys it.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

```hcl
# Complete call: an internal (ILB) ASEv3 with hardening cluster settings, plus the private DNS zone
# that makes an internal ASE actually resolvable: <ase>.appserviceenvironment.net linked to the vnet,
# with apex, wildcard, and *.scm A records pointing at the ASE's internal inbound IP. NOTE: applying
# this for real takes 2 to 4 hours and the environment bills like one Windows I1v2 instance until
# destroyed; the CI self-test only applies it when dispatched with run-live-ase=true. Zone redundancy
# and dedicated hosts are create-time, cost-multiplying options, so they stay off here and are
# covered by the mocked tests. Blocks are ordered by dependency, top to bottom.
locals {
  location    = lookup(var.regions, var.loc, "uksouth")
  rg_name     = "rg-${var.short}-${var.loc}-${terraform.workspace}-ase-cmp"
  vnet_name   = "vnet-${var.short}-${var.loc}-${terraform.workspace}-ase-cmp"
  subnet_name = "snet-ase-${local.vnet_name}"
  ase_name    = "ase-${var.short}-${var.loc}-${terraform.workspace}-cmp"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  environment     = "prd"
  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
  additional_tags = { Application = "terraform-azapi-app-service-environment" }
}

module "rg" {
  source  = "libre-devops/rg/azurerm"
  version = "~> 5.0"

  resource_groups = [{ name = local.rg_name, location = local.location, tags = module.tags.tags }]
}

# Carve the ASE subnet from the vnet address space with the subnet-calculator module (names it with
# the snet-<purpose>-<vnet> convention, so snet-ase-<vnet> matches local.subnet_name).
module "subnet_calculator" {
  source  = "libre-devops/subnet-calculator/azurerm"
  version = "~> 4.0"

  base_cidr = "10.21.0.0/23"
  vnet_name = local.vnet_name

  subnets = [
    { purpose = "ase", size = 24 },
  ]
}

module "network" {
  source  = "libre-devops/network/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  location          = local.location
  tags              = module.tags.tags

  vnet_name     = local.vnet_name
  address_space = [module.subnet_calculator.base_cidr]
  subnets = {
    # An ASEv3 needs a dedicated subnet delegated to Microsoft.Web/hostingEnvironments; a /24 is the
    # recommended size and nothing else can share it.
    (local.subnet_name) = {
      address_prefixes = module.subnet_calculator.network_subnets[local.subnet_name].address_prefixes
      delegations      = ["Microsoft.Web/hostingEnvironments"]
    }
  }
}

# Complete call: an internal ASE with TLS 1.0 disabled, east-west (internal) encryption on, new
# private endpoint connections allowed onto the ILB, and the system-assigned identity set explicitly
# (it is also the default). The identity is what azurerm cannot set; Learn's custom domain suffix
# template uses it to read the certificate from Key Vault.
module "app_service_environment" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  tags              = module.tags.tags

  app_service_environments = {
    (local.ase_name) = {
      subnet_id                              = module.network.subnet_ids[local.subnet_name]
      internal_load_balancing_mode           = "Web, Publishing"
      allow_new_private_endpoint_connections = true
      cluster_settings = {
        "DisableTls1.0"      = "1"
        "InternalEncryption" = "true"
      }
      identity = {
        type = "SystemAssigned"
      }
    }
  }
}

# An internal ASE is only reachable by name once <ase>.appserviceenvironment.net resolves to its ILB
# IP inside the vnet: the zone, the vnet link, and the apex, wildcard, and *.scm records are exactly
# that wiring.
module "private_dns_zone" {
  source  = "libre-devops/private-dns-zone/azurerm"
  version = "~> 5.0"

  resource_group_id = module.rg.ids[local.rg_name]
  tags              = module.tags.tags

  private_dns_zones = {
    ("${local.ase_name}.appserviceenvironment.net") = {
      vnet_links = {
        (local.vnet_name) = { virtual_network_id = module.network.vnet_id }
      }
    }
  }
}

module "private_dns_records" {
  source  = "libre-devops/private-dns-records/azurerm"
  version = "~> 5.0"

  private_dns_zone_id = module.private_dns_zone.private_dns_zone_ids["${local.ase_name}.appserviceenvironment.net"]
  tags                = module.tags.tags

  a_records = {
    "@" = {
      records = module.app_service_environment.internal_inbound_ip_addresses[local.ase_name]
    }
    "*" = {
      records = module.app_service_environment.internal_inbound_ip_addresses[local.ase_name]
    }
    "*.scm" = {
      records = module.app_service_environment.internal_inbound_ip_addresses[local.ase_name]
    }
  }
}
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.12.0, < 3.0.0 |
| <a name="requirement_azurerm"></a> [azurerm](#requirement\_azurerm) | >= 5.0.0, < 6.0.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_app_service_environment"></a> [app\_service\_environment](#module\_app\_service\_environment) | ../../ | n/a |
| <a name="module_network"></a> [network](#module\_network) | libre-devops/network/azurerm | ~> 5.0 |
| <a name="module_private_dns_records"></a> [private\_dns\_records](#module\_private\_dns\_records) | libre-devops/private-dns-records/azurerm | ~> 5.0 |
| <a name="module_private_dns_zone"></a> [private\_dns\_zone](#module\_private\_dns\_zone) | libre-devops/private-dns-zone/azurerm | ~> 5.0 |
| <a name="module_rg"></a> [rg](#module\_rg) | libre-devops/rg/azurerm | ~> 5.0 |
| <a name="module_subnet_calculator"></a> [subnet\_calculator](#module\_subnet\_calculator) | libre-devops/subnet-calculator/azurerm | ~> 4.0 |
| <a name="module_tags"></a> [tags](#module\_tags) | libre-devops/tags/azurerm | ~> 4.0 |

## Resources

No resources.

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_deployed_branch"></a> [deployed\_branch](#input\_deployed\_branch) | Git branch the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_branch. | `string` | `""` | no |
| <a name="input_deployed_repo"></a> [deployed\_repo](#input\_deployed\_repo) | Repository URL the deployment came from. Auto-filled in CI from TF\_VAR\_deployed\_repo. | `string` | `""` | no |
| <a name="input_loc"></a> [loc](#input\_loc) | Outfix: short Azure region code used in resource names (for example uks). | `string` | `"uks"` | no |
| <a name="input_regions"></a> [regions](#input\_regions) | Map of short region codes to Azure region slugs. | `map(string)` | <pre>{<br/>  "eus": "eastus",<br/>  "euw": "westeurope",<br/>  "uks": "uksouth",<br/>  "ukw": "ukwest"<br/>}</pre> | no |
| <a name="input_short"></a> [short](#input\_short) | Infix: short product code used in resource names. | `string` | `"ldo"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_app_service_environment_ids_zipmap"></a> [app\_service\_environment\_ids\_zipmap](#output\_app\_service\_environment\_ids\_zipmap) | Map of ASE name to its name and resource id. |
| <a name="output_dns_suffixes"></a> [dns\_suffixes](#output\_dns\_suffixes) | The DNS suffixes of the App Service Environments. |
| <a name="output_identity_principal_ids"></a> [identity\_principal\_ids](#output\_identity\_principal\_ids) | Map of ASE name to the principal id of its system-assigned identity. |
| <a name="output_internal_inbound_ip_addresses"></a> [internal\_inbound\_ip\_addresses](#output\_internal\_inbound\_ip\_addresses) | The internal (ILB) inbound IP addresses the private DNS records point at. |
| <a name="output_pricing_tiers"></a> [pricing\_tiers](#output\_pricing\_tiers) | The pricing tiers of the App Service Environments. |
| <a name="output_private_dns_zone_ids"></a> [private\_dns\_zone\_ids](#output\_private\_dns\_zone\_ids) | The id of the ASE private DNS zone. |
| <a name="output_tags"></a> [tags](#output\_tags) | The tags applied to the resources. |
<!-- END_TF_DOCS -->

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

locals {
  location    = lookup(var.regions, var.loc, "uksouth")
  rg_name     = "rg-${var.short}-${var.loc}-${terraform.workspace}-ase-min"
  vnet_name   = "vnet-${var.short}-${var.loc}-${terraform.workspace}-ase-min"
  subnet_name = "snet-ase-${local.vnet_name}"
  ase_name    = "ase-${var.short}-${var.loc}-${terraform.workspace}-min"
}

module "tags" {
  source  = "libre-devops/tags/azurerm"
  version = "~> 4.0"

  cost_centre     = "1888/67"
  owner           = "platform@example.com"
  deployed_branch = var.deployed_branch
  deployed_repo   = var.deployed_repo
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

  base_cidr = "10.20.0.0/23"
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

# Minimal call: one internal (ILB) ASEv3 on the delegated subnet, with internal encryption and a
# system-assigned identity by default. NOTE: applying this for real takes 2 to 4 hours and the empty
# environment bills like one Windows I1v2 instance until destroyed.
module "app_service_environment" {
  source = "../../"

  resource_group_id = module.rg.ids[local.rg_name]
  tags              = module.tags.tags

  app_service_environments = {
    (local.ase_name) = {
      subnet_id = module.network.subnet_ids[local.subnet_name]
    }
  }
}

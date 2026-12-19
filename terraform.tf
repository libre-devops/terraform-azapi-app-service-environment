terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    # 2.12.0 is the floor for the moved block in moved.tf: azapi has moved state from azurerm
    # resources since 2.1.0, but 2.8.0 to 2.11.x refused those moves on Terraform's resource
    # identity check (azapi GH-1175, fixed in 2.12.0). 2.12.0 also keeps an ASE in state when its
    # create is interrupted or times out (GH-1183). Its embedded schema knows every default
    # api-version, so schema_validation_enabled = true works on it for an ASE with no identity.
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.12.0, < 3.0.0"
    }
  }
}

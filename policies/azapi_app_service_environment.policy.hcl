# The secure defaults of this module's App Service Environments. In an HCP Terraform or Terraform
# Enterprise policy set they check every Microsoft.Web/hostingEnvironments written with azapi_resource,
# and its networking settings written with azapi_update_resource, whichever module they come from.
policy {
  required_providers {
    azapi = {
      source  = "Azure/azapi"
      version = ">= 2.12.0, < 3.0.0"
    }
  }
}

resource_policy "azapi_resource" "app_service_environment_internal_load_balancer" {
  enforcement_level = "advisory"

  # Azure compares resource types without case.
  filter = core::startswith(core::lower(attrs.type), "microsoft.web/hostingenvironments@")

  enforce {
    condition     = core::try(attrs.body.properties.internalLoadBalancingMode, null) == "Web, Publishing"
    error_message = "Set internalLoadBalancingMode to 'Web, Publishing', so that the apps answer on a private address and not on a public one. Azure takes it only when it creates the environment. Ignore this if the environment is public on purpose."
  }
}

resource_policy "azapi_resource" "app_service_environment_internal_encryption_on" {
  enforcement_level = "advisory"

  filter = core::startswith(core::lower(attrs.type), "microsoft.web/hostingenvironments@")

  enforce {
    condition = core::try(core::anytrue([
      for setting in attrs.body.properties.clusterSettings : setting.name == "InternalEncryption" && setting.value == "true"
    ]), false)
    error_message = "Add InternalEncryption with the value true to clusterSettings (internal_encryption_enabled in the Libre DevOps module), so that traffic between front ends and workers, the pagefile and the worker disks are encrypted. Ignore this if throughput matters more. Divert the traffic of an environment in use first, because the change makes it unstable for some hours."
  }
}

resource_policy "azapi_update_resource" "app_service_environment_remote_debugging_off" {
  enforcement_level = "advisory"

  filter = core::startswith(core::lower(attrs.type), "microsoft.web/hostingenvironments/configurations@")

  locals {
    # Null when the plan does not write the setting. Azure has it off until somebody turns it on.
    remote_debugging = core::try(attrs.body.properties.remoteDebugEnabled, null)
  }

  enforce {
    condition     = local.remote_debugging == null || local.remote_debugging == false
    error_message = "Set remoteDebugEnabled to false (remote_debugging_enabled in the Libre DevOps module), so that no debugger can connect to the apps in the environment. Ignore this while somebody is debugging an app."
  }
}

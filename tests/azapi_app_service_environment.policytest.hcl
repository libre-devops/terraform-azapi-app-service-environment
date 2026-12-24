policytest {
  targets = ["azapi_app_service_environment.policy.hcl"]
}

locals {
  environment = "Microsoft.Web/hostingEnvironments@2022-03-01"
  networking  = "Microsoft.Web/hostingEnvironments/configurations@2022-03-01"
}

# What the module builds when only the required inputs are given.
resource "azapi_resource" "module_defaults" {
  attrs = {
    type = local.environment
    body = {
      kind = "ASEV3"
      properties = {
        clusterSettings           = [{ name = "InternalEncryption", value = "true" }]
        dedicatedHostCount        = 0
        internalLoadBalancingMode = "Web, Publishing"
        zoneRedundant             = false
      }
    }
  }
}

# Other settings may stand beside internal encryption.
resource "azapi_resource" "more_settings" {
  attrs = {
    type = local.environment
    body = {
      properties = {
        clusterSettings           = [{ name = "DisableTls1.0", value = "1" }, { name = "InternalEncryption", value = "true" }]
        internalLoadBalancingMode = "Web, Publishing"
      }
    }
  }
}

resource "azapi_resource" "external" {
  expect_failure = true
  attrs = {
    type = local.environment
    body = {
      properties = {
        clusterSettings           = [{ name = "InternalEncryption", value = "true" }]
        internalLoadBalancingMode = "None"
      }
    }
  }
}

resource "azapi_resource" "load_balancing_mode_left_out" {
  expect_failure = true
  attrs = {
    type = local.environment
    body = {
      properties = {
        clusterSettings = [{ name = "InternalEncryption", value = "true" }]
      }
    }
  }
}

resource "azapi_resource" "no_cluster_settings" {
  expect_failure = true
  attrs = {
    type = local.environment
    body = {
      properties = {
        clusterSettings           = []
        internalLoadBalancingMode = "Web, Publishing"
      }
    }
  }
}

resource "azapi_resource" "cluster_settings_left_out" {
  expect_failure = true
  attrs = {
    type = local.environment
    body = { properties = { internalLoadBalancingMode = "Web, Publishing" } }
  }
}

resource "azapi_resource" "internal_encryption_left_out" {
  expect_failure = true
  attrs = {
    type = local.environment
    body = {
      properties = {
        clusterSettings           = [{ name = "LinuxFipsModeEnabled", value = "true" }]
        internalLoadBalancingMode = "Web, Publishing"
      }
    }
  }
}

resource "azapi_resource" "internal_encryption_false" {
  expect_failure = true
  attrs = {
    type = local.environment
    body = {
      properties = {
        clusterSettings           = [{ name = "InternalEncryption", value = "false" }]
        internalLoadBalancingMode = "Web, Publishing"
      }
    }
  }
}

# Azure takes the type in any case, and so do the policies.
resource "azapi_resource" "type_in_lower_case" {
  expect_failure = true
  attrs = {
    type = "microsoft.web/hostingenvironments@2022-03-01"
    body = {
      properties = {
        clusterSettings           = [{ name = "InternalEncryption", value = "true" }]
        internalLoadBalancingMode = "None"
      }
    }
  }
}

# Other azapi resources are left alone.
resource "azapi_resource" "app_service_plan" {
  attrs = {
    type = "Microsoft.Web/serverfarms@2024-04-01"
    body = { properties = { zoneRedundant = false } }
  }
}

# The networking settings the module writes when only the required inputs are given.
resource "azapi_update_resource" "module_defaults" {
  attrs = {
    type = local.networking
    body = {
      properties = {
        allowNewPrivateEndpointConnections = false
        remoteDebugEnabled                 = false
      }
    }
  }
}

# An update that does not write the setting leaves it as it is in Azure.
resource "azapi_update_resource" "remote_debugging_left_out" {
  attrs = {
    type = local.networking
    body = { properties = { allowNewPrivateEndpointConnections = true } }
  }
}

resource "azapi_update_resource" "remote_debugging_on" {
  expect_failure = true
  attrs = {
    type = local.networking
    body = {
      properties = {
        allowNewPrivateEndpointConnections = false
        remoteDebugEnabled                 = true
      }
    }
  }
}

resource "azapi_update_resource" "networking_type_in_lower_case" {
  expect_failure = true
  attrs = {
    type = "microsoft.web/hostingenvironments/configurations@2022-03-01"
    body = { properties = { remoteDebugEnabled = true } }
  }
}

# Other updates are left alone.
resource "azapi_update_resource" "something_else" {
  attrs = {
    type = "Microsoft.Web/sites/config@2024-04-01"
    body = { properties = { remoteDebugEnabled = true } }
  }
}

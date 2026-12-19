# A caller moving from terraform-azurerm-app-service-environment changes only the module source:
# this block moves each environment's state from azurerm_app_service_environment_v3 to
# azapi_resource, so the ASE is kept, not replaced. azapi converts the state itself (MoveState,
# azapi 2.1.0 and later; 2.12.0 fixed the resource identity it hands back). The networking
# configuration has no azurerm resource of its own, so it plans as one new azapi_update_resource
# per ASE, which writes the same values back. See the README's "Moving from
# terraform-azurerm-app-service-environment".
moved {
  from = azurerm_app_service_environment_v3.this
  to   = azapi_resource.this
}

# terraform-azurerm-app-service-environment 5.1.0 adds each ASE's identity with an
# azapi_resource_action PATCH, because azurerm has no identity for an ASE. This module sets the
# identity on the ASE itself, so the action has no counterpart here. Forget it rather than destroy
# it: an action does nothing on destroy, and the identity stays on the ASE.
removed {
  from = azapi_resource_action.app_service_environment_identity

  lifecycle {
    destroy = false
  }
}

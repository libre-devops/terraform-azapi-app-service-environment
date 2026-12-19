# check blocks run after every plan and apply and emit a warning (without blocking) when an
# invariant is violated. They are the place to enforce module-wide consistency.

# An external ASE exposes every app on public inbound IPs. Internal (ILB) is the secure default;
# going external should be a deliberate decision.
check "prefer_internal_load_balancing" {
  assert {
    condition     = alltrue([for v in values(var.app_service_environments) : v.internal_load_balancing_mode != "None"])
    error_message = "One or more environments set internal_load_balancing_mode = None (an external, internet-facing ASE). Prefer the internal ILB mode and front it deliberately if public exposure is needed."
  }
}

# A module for hours-long, expensive infrastructure that creates nothing is usually a wiring mistake.
check "has_environments" {
  assert {
    condition     = length(var.app_service_environments) > 0
    error_message = "No app_service_environments were supplied, so this module creates nothing."
  }
}

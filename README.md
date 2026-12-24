<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform Azure App Service Environment (azapi)

Creates App Service Environment v3 instances on delegated subnets through azapi, internal (ILB) by
default, with a managed identity and a delete that ends when Azure has finished.

[![CI](https://github.com/libre-devops/terraform-azapi-app-service-environment/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-azapi-app-service-environment/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-azapi-app-service-environment?sort=semver&label=release)](https://github.com/libre-devops/terraform-azapi-app-service-environment/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-azapi-app-service-environment)](./LICENSE)

---

## Overview

The azapi sister of
[terraform-azurerm-app-service-environment](https://github.com/libre-devops/terraform-azurerm-app-service-environment),
with the same inputs, outputs, checks and defaults, so a caller switches by changing only the
module source. It exists for two gaps in `azurerm_app_service_environment_v3` (azurerm 5.16.0):

- **Identity.** Azure accepts a managed identity on `Microsoft.Web/hostingEnvironments`. Learn's
  custom domain suffix template sends `"identity": {"type": "SystemAssigned"}` at api-version
  2022-03-01 so the ASE can read its certificate from Key Vault. azurerm has no identity block, and
  the REST spec declares no identity in any version. This module sets it (see [Identity](#identity)).
- **Delete.** azurerm's delete can wait its whole six hour timeout after Azure has removed the ASE.
  azapi's poller ends the delete at that point (see [Delete behaviour](#delete-behaviour)).

App Service Environment **v3** instances are keyed by name. Each ASE needs a dedicated subnet
delegated to `Microsoft.Web/hostingEnvironments` (a /24 is recommended, one ASE per subnet), and
takes its region from that subnet's virtual network, so there is no `location` input. It covers the
same surface as the azurerm module: load balancing mode, cluster settings (as a map, for example
`DisableTls1.0 = "1"`), zone redundancy, dedicated hosts, private endpoint admission and remote
debugging. The resource group is passed by id.

Secure by default: `internal_load_balancing_mode = "Web, Publishing"`, an **internal ASE on an ILB**
with no public inbound. An internal ASE is only reachable by name once
`<ase>.appserviceenvironment.net` resolves to its internal inbound IP inside the vnet; the complete
example wires that with the `private-dns-zone` and `private-dns-records` modules. A check block warns
when an environment is made external (`"None"`). Internal encryption and a system-assigned identity
are on by default.

> **Cost and time.** Creation and deletion times vary. Allow several hours for a new ASE. An empty
> environment bills at roughly one Windows I1v2 instance until destroyed. `zone_redundant` and
> `dedicated_host_count` multiply cost and force replacement when changed, as does `subnet_id`: get
> them right before the first apply. The CI self-test therefore only **plans** on a plain dispatch;
> the live apply-and-destroy runs only when dispatched with `run-live-ase=true`, and the destroy is a
> separate job with its own time budget so a long apply can never squeeze the teardown out of the
> run.

## Usage

```hcl
module "app_service_environment" {
  source  = "libre-devops/app-service-environment/azapi"
  version = "~> 5.0"

  resource_group_id = module.rg.ids["rg-ldo-uks-prd-001"]
  tags              = module.tags.tags

  app_service_environments = {
    "ase-ldo-uks-prd-001" = {
      subnet_id = module.network.subnet_ids["snet-ase-vnet-ldo-uks-prd-001"]
      cluster_settings = {
        "DisableTls1.0" = "1"
      }
    }
  }
}

# Grant the ASE's identity read access to the custom domain suffix certificate, for example.
# module.app_service_environment.identity_principal_ids["ase-ldo-uks-prd-001"]
```

The calling stack configures both providers: azapi for the ASE, and azurerm for whatever else it
builds. Register `Microsoft.Web` and `Microsoft.Network` (azurerm 5's
`resource_providers_to_register`, as the examples do); azapi registers nothing.

## Same interface as the azurerm module

Every input, output and check of terraform-azurerm-app-service-environment is here with the same
name, type and default, including:

- `internal_load_balancing_mode = "Web, Publishing"` by default, and the `prefer_internal_load_balancing`
  and `has_environments` checks.
- `InternalEncryption = "true"` by default, with the `internal_encryption_enabled = false` opt-out,
  and the caller's `cluster_settings` winning over both.
- `limit_delete_timeout` (default `true`, 90 minutes; `false` waits six hours).
- `resource_group_id` passed by id, and the same validations on subnet ids, duplicate subnets, load
  balancing mode and dedicated hosts.

Added:

| Name | Kind | Default | Purpose |
|------|------|---------|---------|
| `identity` | per-ASE input | unset, meaning SystemAssigned | `{ type = "None" }` for no identity (sent as type `None`); `UserAssigned` or `"SystemAssigned, UserAssigned"` with `identity_ids` |
| `identity_principal_ids` | output | | ASE name to the system-assigned principal id, `null` where there is none |
| `app_service_environment_api_version` | input | `2022-03-01` | ASE PUT, GET, DELETE and the inbound dependencies list |
| `networking_configuration_api_version` | input | `2022-03-01` | `configurations/networking` |
| `virtual_network_api_version` | input | `2025-07-01` | the virtual network read for the region |
| `schema_validation_enabled` | input | `false` | azapi's embedded schema check (see below) |

## Identity

Leave `identity` unset for a system-assigned identity. `{ type = "None" }` is sent as identity type
`None`, so an identity already on the ASE is removed: ARM keeps an identity when a PUT leaves the
identity property out. With `schema_validation_enabled = true` the block is left out instead, and
ARM keeps whatever identity is there. `UserAssigned` and `"SystemAssigned, UserAssigned"` require
`identity_ids`; the other types refuse them. `identity_principal_ids` is `null` for `None` and for
`UserAssigned` alone.

What azapi 2.14.0 does with it, from its source:

- `azapi_resource` adds the identity block to the PUT body (`expandBody`) and sends the body as it
  is. Nothing strips it. The one path that would is `ignore_body_changes` on update, which this
  module does not use.
- The identity read back into state, principal id included, comes from the raw GET response.
- `azapi_update_resource` is different: it merges the body into the GET result and then keeps only
  the properties azapi's embedded schema knows. None of the 19 `Microsoft.Web/hostingEnvironments`
  versions in azapi's schema (2015-08-01 to 2025-03-01) has identity, so an identity sent through
  `azapi_update_resource` would be dropped silently. This module does not do that.
- Schema validation refuses identity on this type. With `schema_validation_enabled = true`,
  `terraform validate` fails with "`identity` is not expected here" at 2022-03-01, 2023-01-01 and
  2025-03-01, and an api-version newer than azapi's schema fails as unknown. So
  `schema_validation_enabled` defaults to `false`, and a validation refuses `true` unless every
  environment sets `identity = { type = "None" }`. With validation on, the module leaves the
  identity block out for `None`, so an identity already on an ASE stays.

2022-03-01 is the default api-version because Learn's template uses it with identity. azapi's
embedded schema has the same writable ASE and networking properties at 2022-03-01, 2022-09-01,
2023-01-01 and 2025-03-01.

> **Not yet proven live.** No live apply of this module has run. If the ASE GET at the chosen
> api-version did not return `identity`, every plan would show the identity again. The live
> self-test (`run-live-ase=true`) should be the first check: a second plan after the apply must show
> no changes, and `identity_principal_ids` must be set. Identity type `None` has not been applied
> either: if the GET returned no identity for an ASE sent `None`, every plan would show the `None`
> block again.

## Delete behaviour

### What happens with azurerm 5.16.0

Captured live with provider debug logging on 19 December 2026 (no ids shown):

1. `DELETE .../hostingEnvironments/<ase>?forceDelete=false` answered **202** with
   `Location: .../hostingEnvironments/<ase>/operations/<id>` and `Retry-After: 20`. There was no
   `Azure-AsyncOperation` header.
2. The operation URL answered **202** every 20 seconds for about seven minutes.
3. Then it answered **404 ResourceNotFound**: "The Resource 'Microsoft.Web/hostingEnvironments/<ase>'
   under resource group '<rg>' was not found". The operation URL is a child of the ASE, and the ASE
   had gone (a GET on the ASE also returned 404).
4. go-azure-sdk's poller treats a 404 as "keep polling", so azurerm waits for its six hour delete
   timeout.

In an earlier run the operation URL answered **200 with an empty body** just before the ASE
vanished, and that destroy finished in 8 minutes 21 seconds. Which answer comes last is a race.

### What happens with azapi 2.14.0

Traced in azapi 2.14.0 and the azcore it vendors (v1.23.2):

| Step | Where | What it does |
|------|-------|--------------|
| 1 | `internal/services/azapi_resource.go:1308-1315` | Sets the delete deadline from `timeouts.delete` (azapi's default is 30 minutes; this module sets 90 minutes or 6 hours). |
| 2 | `internal/clients/resource_client.go:200-209` | Sends the DELETE, accepts 200, 202 or 204, and builds an azcore poller from the response. |
| 3 | azcore `runtime/poller.go:102-109` | No `Azure-AsyncOperation` and no `Operation-Location`, so a `Location` header selects the Location poller (`internal/pollers/loc/loc.go:23-25`). |
| 4 | azcore `runtime/poller.go:255-281`; `resource_client.go:211-213` | Waits for the first `Retry-After` (20 s), then polls, honouring each `Retry-After` (10 s when there is none). |
| 5 | azcore `internal/pollers/loc/loc.go:98-109` | 202 is in progress. Any other 2xx is success. 408, 429 and 5xx keep polling. **Anything else, 404 included, is the terminal state Failed.** |
| 6 | azcore `runtime/poller.go:272-274, 344-350`; `internal/pollers/util.go:169-171` | A terminal state ends the loop; Failed becomes a `ResponseError` carrying the 404. 404 is not in the non-terminal list, so it is returned, not retried. azcore's retry policy also does not retry a 404 (408, 429 and 5xx only). |
| 7 | `internal/clients/resource_client.go:214-219, 405-427` | The error is returned: it is ignored only for a non-ARM host or a 405. |
| 8 | `internal/services/azapi_resource.go:1333`; `utils/response.go:14-16` | `Delete` adds no error when `ResponseErrorWasNotFound(err)`, so Terraform records the ASE as deleted. |

So for the sequence above, `terraform destroy` ends cleanly at the first 404, within one
`Retry-After` (about 20 seconds) of the ASE going. The empty 200 ends it the same way (step 5,
success). Neither sequence can fail or hang the destroy. The files above are unchanged on this path
in azapi 2.12.0 (azcore v1.22.0), the oldest version this module allows.

[`tests/delete-poller/ase_delete_poll_test.go`](./tests/delete-poller/ase_delete_poll_test.go)
replays both sequences against azapi's own `ResourceClient.Delete` with a local TLS server, in a
container with no network. On azapi 2.14.0 both pass: the 404 sequence returns a 404 error that
`ResponseErrorWasNotFound` matches, and the empty 200 returns no error. Terraform test cannot
exercise a provider's delete, so this runs in the provider's source tree; the file says how. Run it
again before raising the azapi constraint past a release that changes azcore's pollers.

One edge: azapi takes any 404 from the operation URL as success. Azure was only seen to answer 404
there once the ASE had gone. If it ever answered 404 while the ASE was still being deleted,
Terraform would drop the ASE from state early, and a later delete of its subnet or resource group
would fail until Azure finished.

### The delete timeout

`limit_delete_timeout` stays, for the same interface. With azapi it no longer works around the hang
(azapi ends a finished delete by itself); it bounds a delete Azure is still running. The measured
deletes took 8 to 9 minutes, so 90 minutes leaves room for a slow one, where azapi's own 30 minute
default would leave little. `limit_delete_timeout = false` waits six hours, as azurerm does.

A timeout stops Terraform waiting; it does not cancel the Azure operation. Check the Azure Activity
Log for the delete result and confirm the ASE is gone before running `terraform destroy` again.

Changing the timeout is an in-place change that azapi applies to state only (timeouts are skipped
on update), so it can be changed just before a destroy with one apply that makes no ARM call.

## Timeouts

| Operation | ASE (`azapi_resource`) | Networking configuration | azapi default |
|-----------|------------------------|--------------------------|---------------|
| create | 6h (azurerm's) | 30m | 30m |
| read | 5m | 5m | 5m |
| update | 6h (azurerm's) | 30m | 30m |
| delete | 90m, or 6h with `limit_delete_timeout = false` | 30m (no ARM call) | 30m |

An ASE create takes about an hour by Learn's account, longer when zone redundant, so azapi's 30
minute default would fail most creates.

## ARM calls

The module makes the calls azurerm 5.16.0 makes for `azurerm_app_service_environment_v3`:

| azurerm | This module |
|---------|-------------|
| GET the subnet's virtual network for its region | `data.azapi_resource.virtual_network` (`virtual_network_api_version`) |
| PUT the ASE (kind `ASEV3`, `dedicatedHostCount` 0 when unset, `clusterSettings`, `internalLoadBalancingMode`, `virtualNetwork`, `zoneRedundant`) and poll | `azapi_resource.this`, the same body plus `identity` |
| PUT `configurations/networking` (`allowNewPrivateEndpointConnections`, `remoteDebugEnabled`) after create and update | `azapi_update_resource.networking` |
| GET the ASE, its networking configuration and `inboundNetworkDependenciesEndpoints` (paged) on read | the resource reads, `response_export_values`, and `data.azapi_resource_list.inbound_network_dependencies` (follows nextLink) |
| DELETE with `forceDelete=false` and poll | `delete_query_parameters = { forceDelete = ["false"] }` |
| ForceNew on name, subnet, load balancing mode, zone redundancy and dedicated host count | name and resource group by azapi; the other four through `replace_triggers_external_values`, from the inputs |

Where it differs:

- **No settle wait on the networking configuration.** azurerm polls the configuration every 10
  seconds until the GET returns what it sent. azapi PUTs then GETs once; a value Azure applies a
  little later shows at the next refresh.
- **The networking PUT is its own resource, and the outputs wait for it.** azurerm writes the
  configuration inside the ASE resource, so whatever takes the ASE id starts after it. Here it is
  `azapi_update_resource.networking`, and every output that hands the ASE on has a `depends_on` on
  it. An App Service plan create that overlaps a write on its ASE can time out at the gateway and
  leave a plan that stays in "Creating" with no worker. Delete such a plan and create it again.
- **The networking PUT is merged.** azurerm sends only its two properties. `azapi_update_resource`
  GETs the configuration, merges them in and PUTs the result, so `ftpEnabled` and
  `inboundIpAddressOverride` keep whatever Azure holds.
- **The ASE update sends the configured body.** azurerm GETs the ASE and PUTs its full model back.
  azapi PUTs only what the module sets, so writable properties it does not manage
  (`upgradePreference`, `frontEndScaleFactor`, `userWhitelistedIpRanges`,
  `customDnsSuffixConfiguration`, `networkingConfiguration`) are left out of the PUT. Whether Azure
  keeps or resets a value set outside Terraform when it is left out has not been tested; manage
  such settings in one place.
- **The region is taken from state after create** (`ignore_changes = [location]`): azapi replaces a
  resource whose planned location is unknown, which a deferred read of the virtual network would
  otherwise cause.

## Internal encryption

Every ASE gets the `InternalEncryption = "true"` cluster setting by default. Microsoft Learn:
it "encrypts internal network traffic in your App Service Environment between the front ends and
workers, encrypts the pagefile and also encrypts the worker disks". Azure leaves it off by default
for throughput, and Learn notes "there can be an effect to your system performance".

Set `internal_encryption_enabled = false` on an environment to leave the setting out. An
`InternalEncryption` entry in `cluster_settings` wins over both, so
`cluster_settings = { InternalEncryption = "false" }` also works.

Turning it on for an ASE that already exists is not quick. Learn: the ASE "is in an unstable
state until the change is fully propagated", which "can take a few hours to complete", and it
recommends against enabling it on an ASE in use. Choose before the ASE is created where you can.

## Upgrading from 5.0.0 to 5.0.1

No input or output is renamed and nothing is replaced. Two changes:

- **`identity = { type = "None" }` removes an identity.** 5.0.0 left the identity block out for
  `None`, and ARM keeps an identity when a PUT leaves the property out, so an ASE that already had
  one kept it. 5.0.1 sends identity type `None`, so the next apply removes the identity from an ASE
  that sets `None`, and an ASE that sets `None` and has no identity shows an in-place update that
  sends it. With `schema_validation_enabled = true` the block is still left out. An ASE that leaves
  `identity` unset or sets another type plans as before.
- **Outputs wait for the networking configuration.** `ids`, `app_service_environment_ids_zipmap`,
  `app_service_environments`, `dns_suffixes`, `identity_principal_ids`, `ip_ssl_address_counts`,
  `locations` and `pricing_tiers` now depend on `azapi_update_resource.networking` as well as the
  ASE. The values are the same; a plan or app that takes one is created after the module has
  finished writing to the ASE, rather than while the networking configuration is still being
  written.

## Moving from terraform-azurerm-app-service-environment

An ASE must never be recreated by a move: it is hours to build and its IPs change. This module
carries a `moved` block (`moved.tf`) from `azurerm_app_service_environment_v3.this` to
`azapi_resource.this`. Terraform 1.8 and later support a `moved` block across resource types when
the target provider implements state moves; azapi does from 2.1.0, and 2.12.0 fixed moving a
resource with an identity, hence `>= 2.12.0`.

1. Plan the azurerm module call first: it should show no changes, so the state matches Azure.
2. Change only the source (and version) to this module. Keep the module call's name and the
   `app_service_environments` keys, so the addresses line up.
3. Make sure `resource_group_id` matches the resource group segment of the ASE's id **exactly,
   casing included**. azapi compares `parent_id` and `name` with case, and a difference forces a
   replacement.
4. Add `provider "azapi" {}` to the calling stack and run `terraform init -upgrade`.
5. Plan. Expect `azapi_resource.this[...] will be updated in-place (moved from
   azurerm_app_service_environment_v3.this[...])`, one `azapi_update_resource.networking` to add
   per ASE, and **0 to destroy**. Stop if the plan shows any replacement or destroy of an ASE.
   Moving from azurerm module 5.1.0 or later also lists
   `azapi_resource_action.app_service_environment_identity[...]` as removed from state, not
   destroyed: that is the azurerm module's identity PATCH, which this module replaces with the
   ASE's own identity (a `removed` block in `moved.tf`).
6. Apply. The in-place update is one ASE PUT: it adds the system-assigned identity (set
   `identity = { type = "None" }` first to move without one) and records the body, timeouts and
   replacement triggers in state. The networking entry GETs and PUTs back the configuration the
   ASE already has.

[`tests/move.tftest.hcl`](./tests/move.tftest.hcl) builds an ASE with the released azurerm module
(5.0.1, mocked) and plans this module against the same state: the ASE keeps its id, and
`terraform test -verbose` shows "updated in-place (moved from ...)" and "0 to destroy". Without
`moved.tf` the test fails.

Why the move cannot replace the ASE: azapi's state move fills `id`, `name`, `parent_id` and `type`
from the azurerm id, and the next read fills the body, location and identity from Azure. The
replacement triggers use `replace_triggers_external_values`, which replaces only when both the old
and the new value are set; after a move the old value is empty, so the first plan records them
without a replacement. The module does not use `replace_triggers_refs`, which compares against the
state body and could trip on the shape Azure returns.

To move back, use a `removed` block (with `lifecycle { destroy = false }`) in this module's place
and an `import` block in the azurerm module's.

## Examples

- [`examples/minimal`](./examples/minimal) - a delegated /24 subnet (subnet-calculator and network
  modules) and one internal ASE with the secure defaults.
- [`examples/complete`](./examples/complete) - an internal ASE with hardening cluster settings,
  private endpoint admission and an explicit system-assigned identity, plus the
  `<ase>.appserviceenvironment.net` private DNS zone, vnet link, and apex/wildcard/scm records that
  make an internal ASE resolvable. Zone redundancy and dedicated hosts are covered by the mocked
  tests rather than applied live (both multiply cost and force replacement).

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `app_service_environment_internal_load_balancer` | `azapi_resource` | Set `internalLoadBalancingMode` to 'Web, Publishing', so that the apps answer on a private address and not on a public one. Azure takes it only when it creates the environment. Ignore this if the environment is public on purpose. |
| `app_service_environment_internal_encryption_on` | `azapi_resource` | Add InternalEncryption with the value true to `clusterSettings` (`internal_encryption_enabled` in the Libre DevOps module), so that traffic between front ends and workers, the pagefile and the worker disks are encrypted. Ignore this if throughput matters more. Divert the traffic of an environment in use first, because the change makes it unstable for some hours. |
| `app_service_environment_remote_debugging_off` | `azapi_update_resource` | Set `remoteDebugEnabled` to false (`remote_debugging_enabled` in the Libre DevOps module), so that no debugger can connect to the apps in the environment. Ignore this while somebody is debugging an app. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just`, or `uv tool add rust-just` then `uv run just <recipe>`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs` (the plan/apply/destroy recipes mirror the action,
including the storage firewall dance; `just e2e` applies an example then always destroys it,
defaulting to `minimal`, so nothing is left running; remember an ASE apply is hours, not minutes).
Releasing is also `just`: `just increment-release [patch|minor|major]` bumps, tags, and publishes a
GitHub release, and the Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Where the finding is out of this module's
scope, point the justification at the Libre DevOps module that does address it (for example the
private-endpoint module). Both the file and this table are reviewed in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_azapi"></a> [azapi](#requirement\_azapi) | >= 2.12.0, < 3.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_azapi"></a> [azapi](#provider\_azapi) | >= 2.12.0, < 3.0.0 |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [azapi_resource.this](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/resource) | resource |
| [azapi_update_resource.networking](https://registry.terraform.io/providers/Azure/azapi/latest/docs/resources/update_resource) | resource |
| [azapi_resource.virtual_network](https://registry.terraform.io/providers/Azure/azapi/latest/docs/data-sources/resource) | data source |
| [azapi_resource_list.inbound_network_dependencies](https://registry.terraform.io/providers/Azure/azapi/latest/docs/data-sources/resource_list) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_app_service_environment_api_version"></a> [app\_service\_environment\_api\_version](#input\_app\_service\_environment\_api\_version) | api-version for Microsoft.Web/hostingEnvironments: the environment's PUT, GET and DELETE, and the<br/>list of its inbound network dependencies. Defaults to 2022-03-01, the version Microsoft Learn's<br/>custom domain suffix template uses to give an ASE a managed identity. No version of the API spec<br/>declares identity on an ASE, so every version is sent with schema validation off by default (see<br/>schema\_validation\_enabled). Every version from 2022-03-01 to 2025-03-01 in azapi's embedded<br/>schema has the same writable properties. | `string` | `"2022-03-01"` | no |
| <a name="input_app_service_environments"></a> [app\_service\_environments](#input\_app\_service\_environments) | App Service Environment v3 instances to create, keyed by ASE name. Each needs a subnet\_id<br/>delegated to Microsoft.Web/hostingEnvironments (a /24 is recommended); one ASE per subnet, and<br/>the subnet cannot host anything else. The ASE's region comes from the subnet's virtual network.<br/><br/>Secure defaults: internal\_load\_balancing\_mode "Web, Publishing" (an internal ASE on an ILB;<br/>consumers wire the <ase>.appserviceenvironment.net private DNS zone to the internal inbound IP,<br/>as the complete example shows). Set it to "None" for an external, internet-facing ASE.<br/>cluster\_settings is a map of setting name to value (for example DisableTls1.0 = "1").<br/>Internal encryption is on by default: the module adds InternalEncryption = "true", which<br/>encrypts traffic between the front ends and workers, the pagefile and the worker disks. Set<br/>internal\_encryption\_enabled = false to leave it out; an InternalEncryption entry in<br/>cluster\_settings wins over both. Turning it on for an existing ASE leaves the ASE unstable for<br/>hours (see the README's Internal encryption section). zone\_redundant spreads the ASE across<br/>availability zones (create-time only); dedicated\_host\_count deploys onto dedicated hosts (2, and<br/>incompatible with zone redundancy). Changing subnet\_id, zone\_redundant, or dedicated\_host\_count<br/>forces a new ASE, which is hours of churn: get them right first.<br/><br/>identity: leave it unset for a system-assigned managed identity, which a custom domain suffix<br/>needs to read its certificate from Key Vault. { type = "None" } leaves the ASE with no identity;<br/>UserAssigned or "SystemAssigned, UserAssigned" take identity\_ids.<br/><br/>Terraform waits up to 90 minutes for each ASE deletion. Set limit\_delete\_timeout = false<br/>to wait up to 6 hours instead, the azurerm provider's default. A timeout does not cancel the<br/>Azure operation. | <pre>map(object({<br/>    subnet_id                              = string<br/>    internal_load_balancing_mode           = optional(string, "Web, Publishing")<br/>    allow_new_private_endpoint_connections = optional(bool, false)<br/>    dedicated_host_count                   = optional(number)<br/>    zone_redundant                         = optional(bool, false)<br/>    remote_debugging_enabled               = optional(bool, false)<br/>    cluster_settings                       = optional(map(string), {})<br/>    limit_delete_timeout                   = optional(bool, true)<br/>    internal_encryption_enabled            = optional(bool, true)<br/><br/>    # Identity. Unset means SystemAssigned; type "None" means no identity.<br/>    identity = optional(object({<br/>      type         = string<br/>      identity_ids = optional(list(string))<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_networking_configuration_api_version"></a> [networking\_configuration\_api\_version](#input\_networking\_configuration\_api\_version) | api-version for Microsoft.Web/hostingEnvironments/configurations (the environment's networking<br/>configuration, which holds allow\_new\_private\_endpoint\_connections, remote debugging and the<br/>inbound and outbound IP addresses). Defaults to 2022-03-01, the same version as the<br/>environment. Keep it to a version in azapi's embedded schema: azapi\_update\_resource sends only<br/>the properties that schema knows. | `string` | `"2022-03-01"` | no |
| <a name="input_resource_group_id"></a> [resource\_group\_id](#input\_resource\_group\_id) | Resource id of the resource group to create the environments in. The name and subscription are parsed from it (pass the rg module's ids output). | `string` | n/a | yes |
| <a name="input_schema_validation_enabled"></a> [schema\_validation\_enabled](#input\_schema\_validation\_enabled) | Validate each environment's request against the schema embedded in the azapi provider at plan.<br/>Off by default, because no version of that schema (or of the Azure REST API spec it is built<br/>from) declares identity on Microsoft.Web/hostingEnvironments, although Azure accepts one: with<br/>it on, azapi refuses the request with "`identity` is not expected here". Turn it on only when<br/>every environment sets identity = { type = "None" } and app\_service\_environment\_api\_version is<br/>a version azapi knows. The networking configuration has no such switch: azapi\_update\_resource<br/>does not validate. | `bool` | `false` | no |
| <a name="input_tags"></a> [tags](#input\_tags) | Tags applied to the environments. | `map(string)` | `{}` | no |
| <a name="input_virtual_network_api_version"></a> [virtual\_network\_api\_version](#input\_virtual\_network\_api\_version) | api-version for Microsoft.Network/virtualNetworks, used only to read the region of the virtual<br/>network that holds each ASE's subnet, as azurerm does. Defaults to 2025-07-01, the version<br/>azurerm 5.16.0 reads it with. | `string` | `"2025-07-01"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_app_service_environment_ids_zipmap"></a> [app\_service\_environment\_ids\_zipmap](#output\_app\_service\_environment\_ids\_zipmap) | Map of ASE name to an object of its name and resource id, for easy composition. |
| <a name="output_app_service_environments"></a> [app\_service\_environments](#output\_app\_service\_environments) | Map of ASE name to its useful attributes. |
| <a name="output_dns_suffixes"></a> [dns\_suffixes](#output\_dns\_suffixes) | Map of ASE name to its DNS suffix (<name>.appserviceenvironment.net for an internal ASE). |
| <a name="output_external_inbound_ip_addresses"></a> [external\_inbound\_ip\_addresses](#output\_external\_inbound\_ip\_addresses) | Map of ASE name to its external inbound IP addresses (external ASEs). |
| <a name="output_identity_principal_ids"></a> [identity\_principal\_ids](#output\_identity\_principal\_ids) | Map of ASE name to the principal id of its system-assigned identity (null where it has none: identity None or UserAssigned only). |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of ASE name to resource id. |
| <a name="output_inbound_network_dependencies"></a> [inbound\_network\_dependencies](#output\_inbound\_network\_dependencies) | Map of ASE name to its inbound network dependencies (description, addresses, ports), for building NSG rules. |
| <a name="output_internal_inbound_ip_addresses"></a> [internal\_inbound\_ip\_addresses](#output\_internal\_inbound\_ip\_addresses) | Map of ASE name to its internal (ILB) inbound IP addresses; point the private DNS zone records here. |
| <a name="output_ip_ssl_address_counts"></a> [ip\_ssl\_address\_counts](#output\_ip\_ssl\_address\_counts) | Map of ASE name to the number of IP SSL addresses reserved for it. |
| <a name="output_linux_outbound_ip_addresses"></a> [linux\_outbound\_ip\_addresses](#output\_linux\_outbound\_ip\_addresses) | Map of ASE name to the outbound IP addresses of its Linux workers. |
| <a name="output_locations"></a> [locations](#output\_locations) | Map of ASE name to the region it landed in (derived from the subnet's virtual network). |
| <a name="output_pricing_tiers"></a> [pricing\_tiers](#output\_pricing\_tiers) | Map of ASE name to its pricing tier (Isolated v2). |
| <a name="output_resource_group_name"></a> [resource\_group\_name](#output\_resource\_group\_name) | Resource group name parsed from resource\_group\_id. |
| <a name="output_subscription_id"></a> [subscription\_id](#output\_subscription\_id) | Subscription id parsed from resource\_group\_id. |
| <a name="output_windows_outbound_ip_addresses"></a> [windows\_outbound\_ip\_addresses](#output\_windows\_outbound\_ip\_addresses) | Map of ASE name to the outbound IP addresses of its Windows workers. |
<!-- END_TF_DOCS -->

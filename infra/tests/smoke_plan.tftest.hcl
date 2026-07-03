# tests/smoke_plan.tftest.hcl — L1: free, plan-only wiring assertions.
# Run: tofu test -filter=tests/smoke_plan.tftest.hcl -var-file=smoke.tfvars
# Nothing here creates infrastructure.

variables {
  environment = "smoke"
  name_prefix = "smk-plan"
}

# ── Wiring & shape ───────────────────────────────────────────────────────────

run "plan_shape" {
  command = plan

  # Sizing actually lands where intended (guards against a hardcoded SKU).
  assert {
    condition     = azurerm_service_plan.main.sku_name == var.app_service_sku
    error_message = "App Service SKU is hardcoded somewhere — smoke profile can't shrink it"
  }

  # Naming carries the prefix → parallel runs can't collide, sweeps can find us.
  assert {
    condition     = startswith(azurerm_resource_group.main.name, var.name_prefix)
    error_message = "Resource group name ignores name_prefix: ${azurerm_resource_group.main.name}"
  }

  # Teardown enabler is actually honored.
  assert {
    condition     = azurerm_key_vault.main.purge_protection_enabled == false
    error_message = "Smoke profile must be destroyable: Key Vault purge protection must be off"
  }
}

# ── Sweepability: the purpose tag reaches resources ──────────────────────────

run "tags_present" {
  command = plan

  assert {
    condition     = azurerm_resource_group.main.tags["purpose"] == "smoke-test"
    error_message = "purpose=smoke-test tag missing — orphan sweep can't identify this run"
  }

  assert {
    condition     = azurerm_storage_account.main.tags["run_id"] == var.run_id
    error_message = "run_id tag not plumbed to storage — parallel runs and sweep will be ambiguous"
  }
}

# ── Security posture (cheapest place to catch it) ────────────────────────────

run "network_posture" {
  command = plan

  # No NSG rule opens SSH/RDP to the Internet.
  assert {
    condition = alltrue([
      for r in azurerm_network_security_group.apps.security_rule :
      !(contains(["Internet", "*", "0.0.0.0/0"], r.source_address_prefix) &&
        contains(["22", "3389"], r.destination_port_range) &&
        r.access == "Allow" && r.direction == "Inbound")
    ])
    error_message = "An NSG rule opens SSH/RDP (22/3389) to the Internet"
  }

  # The relational data tier is not internet-reachable.
  assert {
    condition     = azurerm_mssql_server.main.public_network_access_enabled == false
    error_message = "Azure SQL must not be publicly reachable in smoke"
  }
}

# ── Negative test: invalid input must be rejected by the variable validation ─

run "rejects_public_sql_in_smoke" {
  command = plan

  variables {
    allow_public_sql = true
  }

  # Points at the variable whose `validation` block must trip.
  # expect_failures only sees custom conditions (validation/pre/postcondition/check),
  # never provider-side errors — the real network deny is proven live at L3.
  expect_failures = [
    var.allow_public_sql,
  ]
}

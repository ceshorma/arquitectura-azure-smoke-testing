# tests/smoke_plan.tftest.hcl — L1: free, plan-only wiring assertions.
# Run: tofu test -filter=tests/smoke_plan.tftest.hcl -var-file=smoke.tfvars
# Nothing here creates infrastructure. Adapt resource addresses to the module.

variables {
  environment = "smoke"
  name_prefix = "smk-plan"
}

# ── Wiring & shape ───────────────────────────────────────────────────────────

run "plan_shape" {
  command = plan

  # Sizing actually lands where intended (guards against hardcoded overrides)
  assert {
    condition     = aws_instance.app.instance_type == var.instance_type
    error_message = "Instance type is hardcoded somewhere — smoke profile can't shrink it"
  }

  # Naming carries the prefix → parallel runs can't collide, sweeps can find us
  assert {
    condition     = startswith(aws_db_instance.main.identifier, var.name_prefix)
    error_message = "DB identifier ignores name_prefix: ${aws_db_instance.main.identifier}"
  }

  # Teardown enablers are actually honored
  assert {
    condition     = aws_db_instance.main.deletion_protection == false && aws_db_instance.main.skip_final_snapshot == true
    error_message = "Smoke profile must be destroyable: deletion_protection off, skip_final_snapshot on"
  }
}

# ── Security posture (cheapest place to catch it) ────────────────────────────

run "no_world_open_admin_ports" {
  command = plan

  assert {
    condition = alltrue([
      for rule in aws_security_group.app.ingress :
      !(contains(rule.cidr_blocks, "0.0.0.0/0") && contains([22, 3389], rule.from_port))
    ])
    error_message = "A security group opens SSH/RDP to the world"
  }
}

# ── Negative test: invalid input must be rejected by validations ─────────────

run "rejects_public_database" {
  command = plan

  variables {
    publicly_accessible = true
  }

  # Points at the variable whose `validation` block must trip.
  # Note: expect_failures only sees custom conditions (validation/pre/postcondition/check),
  # never provider-side errors — real denies are proven at L3 (deep-probes.md §6).
  expect_failures = [
    var.publicly_accessible,
  ]
}

# tests/smoke_apply.tftest.hcl — L3: ephemeral real deployment + live probes.
#
# Run ONLY through the orchestrator (cost gate + timeout + sweep):
#   bash ../tofu-smoke-testing/scripts/run_smoke.sh -l 3 -v smoke.tfvars -b 1.00 -m 30
#
# Everything created here is destroyed automatically when the file finishes,
# pass or fail. No provider block: region comes from var.location and tags from
# local.common_tags (run_id/purpose) — Azure has no provider default_tags, so
# sweepability is plumbed through the module, not the provider.
#
# Prereqs on the runner: `az login` (probes call the ARM control plane) + curl.

variables {
  environment = "smoke"
  # run_id / name_prefix arrive via TF_VAR_* from run_smoke.sh
}

# ── 1. Deploy the architecture under test ────────────────────────────────────

run "deploy" {
  command = apply

  # Assert on the probe surface, not just "it applied".
  assert {
    condition     = output.api_default_hostname != ""
    error_message = "No API hostname in outputs — web entry point missing"
  }
  assert {
    condition     = output.queue_name != ""
    error_message = "No Service Bus queue in outputs — async spine missing"
  }
  assert {
    condition     = output.blob_endpoint != ""
    error_message = "No blob endpoint in outputs — storage missing"
  }
  assert {
    condition     = output.foundry_endpoint != ""
    error_message = "No Foundry endpoint in outputs — AI tier missing"
  }
}

# ── 2. Reachability: API App Service answers over TLS (wait-until-healthy) ───
# The default App Service page returns 200 with no app code deployed, so this
# proves platform + TLS wiring — NOT the FastAPI app's behavior.

run "api_reachable_over_tls" {
  command = apply

  module {
    source = "./tests/checks/command"
  }

  variables {
    script = "code=$(curl -s -o /dev/null -w '%%{http_code}' --retry 20 --retry-delay 6 --retry-all-errors 'https://${run.deploy.api_default_hostname}/'); printf '{\"code\":\"%s\"}' \"$code\""
  }

  assert {
    condition     = output.result.code == "200"
    error_message = "API App Service never served its default page over TLS (last HTTP ${output.result.code})"
  }
}

# ── 3. Data posture: blobs are not anonymously public (control plane / ARM) ──

run "blob_public_access_disabled" {
  command = apply

  module {
    source = "./tests/checks/command"
  }

  variables {
    script = "v=$(az storage account show -g '${run.deploy.resource_group_name}' -n '${run.deploy.storage_account_name}' --query allowBlobPublicAccess -o tsv); printf '{\"public\":\"%s\"}' \"$v\""
  }

  assert {
    condition     = output.result.public == "false"
    error_message = "Storage allows anonymous blob access — inputs/validated/outputs would be world-readable"
  }
}

# ── 4. Async spine exists: the optimization queue is really there ────────────

run "queue_exists" {
  command = apply

  module {
    source = "./tests/checks/command"
  }

  variables {
    script = "n=$(az servicebus queue show -g '${run.deploy.resource_group_name}' --namespace-name '${run.deploy.servicebus_namespace}' -n '${run.deploy.queue_name}' --query name -o tsv 2>/dev/null); printf '{\"name\":\"%s\"}' \"$n\""
  }

  assert {
    condition     = output.result.name == "optimization"
    error_message = "Service Bus queue 'optimization' not found — worker trigger spine missing"
  }
}

# ── 5. Network posture proven live: Azure SQL denies the public internet ─────

run "sql_not_public" {
  command = apply

  module {
    source = "./tests/checks/command"
  }

  variables {
    script = "v=$(az sql server show -g '${run.deploy.resource_group_name}' -n '${run.deploy.sql_server_name}' --query publicNetworkAccess -o tsv); printf '{\"access\":\"%s\"}' \"$v\""
  }

  assert {
    condition     = output.result.access == "Disabled"
    error_message = "Azure SQL public network access is not Disabled — data tier is internet-exposed"
  }
}

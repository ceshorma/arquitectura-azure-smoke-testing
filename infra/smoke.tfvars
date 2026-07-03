# smoke.tfvars — the smoke profile: SAME TOPOLOGY as arquitectura.md, MINIMAL
# CAPACITY. run_smoke.sh also exports TF_VAR_run_id / TF_VAR_name_prefix with a
# unique id; the values here are fallbacks for a manual run.
# Sizing rationale: tofu-smoke-testing/references/cost-control.md (Azure table).

environment = "smoke"
name_prefix = "smk"
location    = "eastus2"

tags = {
  purpose = "smoke-test"
}

# ── Capacity floor — same shape, smallest SKUs ───────────────────────────────
app_service_sku = "B1"    # prod: B2 x3
sql_sku_name    = "Basic" # prod: Standard / 100 DTU
sql_max_size_gb = 2
search_sku      = "basic" # prod: S1
servicebus_sku  = "Basic" # prod: Standard/Premium
foundry_sku     = "S0"

storage_replication  = "LRS"
log_retention_days   = 30
container_job_cpu    = 0.5
container_job_memory = "1Gi"

# ── Teardown enablers — without these, "ephemeral" becomes a permanent bill ──
key_vault_purge_protection = false
sql_zone_redundant         = false

# ── Topology / network ───────────────────────────────────────────────────────
vnet_address_space = ["10.42.0.0/16"]
subnet_apps_prefix = "10.42.1.0/24"
subnet_pe_prefix   = "10.42.2.0/24"

# Negative-test lever stays OFF here; the L1 test flips it to prove rejection.
allow_public_sql = false

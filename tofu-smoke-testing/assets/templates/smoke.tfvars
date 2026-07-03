# smoke.tfvars — the smoke profile: SAME TOPOLOGY, MINIMAL CAPACITY.
# Adapt variable names to the module under test; delete what doesn't exist.
# Sizing rationale and per-cloud tables: references/cost-control.md

environment = "smoke"

# Identity & sweepability — run_smoke.sh also exports TF_VAR_run_id /
# TF_VAR_name_prefix with a unique id; values here are fallbacks.
name_prefix = "smk"
tags = {
  purpose = "smoke-test"
}

# Capacity floor (AWS flavor shown; see cost-control.md for GCP/Azure)
instance_type         = "t4g.micro"
db_instance_class     = "db.t4g.micro"
db_allocated_storage  = 20
desired_count         = 1
min_size              = 1
max_size              = 1

# Topology simplifiers — single AZ unless HA is the claim under test
multi_az           = false
single_nat_gateway = true

# Teardown enablers — without these, `tofu test` cannot clean up and the
# "ephemeral" test becomes a permanent bill.
deletion_protection     = false
skip_final_snapshot     = true
force_destroy           = true
backup_retention_period = 0

# Noise reducers
enable_performance_insights = false
monitoring_interval         = 0

# variables.tf — everything a smoke profile needs to turn: sizing knobs,
# identity/sweep tags, teardown gates, and the one negative-test lever.

# ── Identity & region ────────────────────────────────────────────────────────

variable "location" {
  type        = string
  default     = "eastus2"
  description = "Azure region for all resources. Smoke pins ONE cheap region; eastus2 has broad service + Static Web App availability."
}

variable "environment" {
  type        = string
  default     = "smoke"
  description = "Environment label; 'smoke' also arms the negative validation on allow_public_sql."
}

variable "name_prefix" {
  type        = string
  default     = "smk"
  description = "Prefix for every resource name. run_smoke.sh injects a unique value via TF_VAR_name_prefix so parallel runs never collide."
}

variable "run_id" {
  type        = string
  default     = "local"
  description = "Unique run id, tagged on EVERYTHING. run_smoke.sh injects TF_VAR_run_id; sweep_orphans.sh finds leftovers by this tag (Azure has no provider default_tags)."
}

variable "tags" {
  type        = map(string)
  default     = { purpose = "smoke-test" }
  description = "Base tags, merged with run_id and applied to every resource."
}

# ── Sizing (smoke shrinks these; production overrides via its own tfvars) ─────

variable "app_service_sku" {
  type        = string
  default     = "B1"
  description = "App Service plan SKU. Smoke: B1 (~$0.018/h). Prod in arquitectura.md: B2 x3."
}

variable "sql_sku_name" {
  type        = string
  default     = "Basic"
  description = "Azure SQL database SKU. Smoke: Basic (~$0.007/h, 2GB cap). Prod: Standard/100 DTU."
}

variable "sql_max_size_gb" {
  type    = number
  default = 2
}

variable "search_sku" {
  type        = string
  default     = "basic"
  description = "AI Search SKU. Smoke: basic (~$0.10/h; supports the private endpoint). Prod: S1. 'free' is $0 but allows no private endpoint and only one per subscription."
}

variable "servicebus_sku" {
  type        = string
  default     = "Basic"
  description = "Service Bus namespace SKU. Basic supports queues at ~$0. NOTE: a Service Bus private endpoint requires Premium, so it is intentionally excluded from the smoke topology."
}

variable "storage_replication" {
  type    = string
  default = "LRS"
}

variable "foundry_sku" {
  type        = string
  default     = "S0"
  description = "SKU for the Azure AI Services account standing in for Microsoft Foundry (best-effort). S0 is pay-per-use (~$0 at idle)."
}

variable "log_retention_days" {
  type    = number
  default = 30
}

variable "container_job_cpu" {
  type    = number
  default = 0.5
}

variable "container_job_memory" {
  type    = string
  default = "1Gi"
}

# ── Networking ───────────────────────────────────────────────────────────────

variable "vnet_address_space" {
  type    = list(string)
  default = ["10.42.0.0/16"]
}

variable "subnet_apps_prefix" {
  type        = string
  default     = "10.42.1.0/24"
  description = "Subnet for App Service regional VNet integration (delegated to Microsoft.Web/serverFarms)."
}

variable "subnet_pe_prefix" {
  type        = string
  default     = "10.42.2.0/24"
  description = "Subnet that hosts the private endpoints (network policies disabled)."
}

# ── Teardown gates (destroy-blockers held OFF for smoke) ──────────────────────

variable "key_vault_purge_protection" {
  type        = bool
  default     = false
  description = "MUST be false in smoke — purge protection makes an ephemeral Key Vault undeletable for the retention window."
}

variable "sql_zone_redundant" {
  type    = bool
  default = false
}

# ── Negative-test lever ───────────────────────────────────────────────────────
# Wired to azurerm_mssql_server.public_network_access_enabled. The L1 test sets
# this true and expects the validation below to reject it (expect_failures).

variable "allow_public_sql" {
  type        = bool
  default     = false
  description = "Whether Azure SQL accepts public network access. Forbidden in the smoke profile."

  validation {
    condition     = !(var.environment == "smoke" && var.allow_public_sql)
    error_message = "Public network access to Azure SQL is forbidden in the smoke profile."
  }
}

variable "sql_admin_login" {
  type    = string
  default = "smokeadmin"
}

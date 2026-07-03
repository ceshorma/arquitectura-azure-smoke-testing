# main.tf — the Codelco purchase-optimization platform (arquitectura.md), same
# topology at minimal size. Every resource carries local.common_tags so the
# tag-based orphan sweep can find it. Data-plane services stay ARM-creatable
# (public access on where tofu must reach them; private endpoints add the shape).

data "azurerm_client_config" "current" {}

resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
  numeric = true
}

resource "random_password" "sql" {
  length           = 24
  special          = true
  override_special = "!#$%*()-_=+[]"
}

locals {
  common_tags      = merge(var.tags, { run_id = var.run_id })
  sanitized_prefix = substr(lower(replace(var.name_prefix, "-", "")), 0, 12)

  # Globally-unique, length-bounded names for services with strict naming rules.
  storage_name = "${local.sanitized_prefix}st${random_string.suffix.result}"
  kv_name      = substr("${local.sanitized_prefix}kv${random_string.suffix.result}", 0, 24)
  search_name  = "${local.sanitized_prefix}search${random_string.suffix.result}"

  foundry_endpoint = azurerm_cognitive_account.foundry.endpoint
}

# ── Resource group ───────────────────────────────────────────────────────────

resource "azurerm_resource_group" "main" {
  name     = "${var.name_prefix}-rg"
  location = var.location
  tags     = local.common_tags
}

# ── Networking: VNet, subnets, NSG (arquitectura.md §Red Virtual) ────────────

resource "azurerm_virtual_network" "main" {
  name                = "${var.name_prefix}-vnet"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  address_space       = var.vnet_address_space
  tags                = local.common_tags
}

resource "azurerm_subnet" "apps" {
  name                 = "apps"
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name
  address_prefixes     = [var.subnet_apps_prefix]

  # Regional VNet integration for the App Services (API + ChatAPI).
  delegation {
    name = "webapp"
    service_delegation {
      name    = "Microsoft.Web/serverFarms"
      actions = ["Microsoft.Network/virtualNetworks/subnets/action"]
    }
  }
}

resource "azurerm_subnet" "private_endpoints" {
  name                              = "private-endpoints"
  resource_group_name               = azurerm_resource_group.main.name
  virtual_network_name              = azurerm_virtual_network.main.name
  address_prefixes                  = [var.subnet_pe_prefix]
  private_endpoint_network_policies = "Disabled"
}

resource "azurerm_network_security_group" "apps" {
  name                = "${var.name_prefix}-nsg"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  # Public entry is HTTPS only. Deliberately NO 22/3389 from the Internet —
  # the L1 network_posture test asserts exactly this.
  security_rule {
    name                       = "allow-https-inbound"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "443"
    source_address_prefix      = "Internet"
    destination_address_prefix = "*"
  }

  tags = local.common_tags
}

resource "azurerm_subnet_network_security_group_association" "apps" {
  subnet_id                 = azurerm_subnet.apps.id
  network_security_group_id = azurerm_network_security_group.apps.id
}

# ── Identity: shared managed identity for API / Worker / ChatAPI ─────────────

resource "azurerm_user_assigned_identity" "app" {
  name                = "${var.name_prefix}-id"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.common_tags
}

# ── Observability (arquitectura.md §Monitoreo y Logs) ────────────────────────

resource "azurerm_log_analytics_workspace" "main" {
  name                = "${var.name_prefix}-law"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_days
  tags                = local.common_tags
}

resource "azurerm_application_insights" "main" {
  name                = "${var.name_prefix}-appi"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  workspace_id        = azurerm_log_analytics_workspace.main.id
  application_type    = "web"
  tags                = local.common_tags
}

# ── Storage: Excel inputs, validated, HiGHS outputs (§Almacenamiento) ────────
# Public access stays ON so tofu can create containers from the runner; blobs
# are never anonymously public (allow_nested_items_to_be_public = false). The
# private endpoint below adds the real network shape.

resource "azurerm_storage_account" "main" {
  name                            = local.storage_name
  resource_group_name             = azurerm_resource_group.main.name
  location                        = azurerm_resource_group.main.location
  account_tier                    = "Standard"
  account_replication_type        = var.storage_replication
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false
  public_network_access_enabled   = true
  tags                            = local.common_tags
}

resource "azurerm_storage_container" "inputs" {
  name                  = "inputs"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}

resource "azurerm_storage_container" "validated" {
  name                  = "validated"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}

resource "azurerm_storage_container" "outputs" {
  name                  = "outputs"
  storage_account_id    = azurerm_storage_account.main.id
  container_access_type = "private"
}

# ── Azure SQL: scenarios, runs, KPIs, chat_messages, users (§Base de Datos) ──

resource "azurerm_mssql_server" "main" {
  name                          = "${var.name_prefix}-sql"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  version                       = "12.0"
  administrator_login           = var.sql_admin_login
  administrator_login_password  = random_password.sql.result
  minimum_tls_version           = "1.2"
  public_network_access_enabled = var.allow_public_sql # smoke: false
  tags                          = local.common_tags
}

resource "azurerm_mssql_database" "main" {
  name           = "${var.name_prefix}-db"
  server_id      = azurerm_mssql_server.main.id
  sku_name       = var.sql_sku_name
  max_size_gb    = var.sql_max_size_gb
  zone_redundant = var.sql_zone_redundant
  tags           = local.common_tags
}

# ── Service Bus queue: async optimization spine (§Cola de Trabajo) ───────────

resource "azurerm_servicebus_namespace" "main" {
  name                = "${var.name_prefix}-sb"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = var.servicebus_sku
  tags                = local.common_tags
}

resource "azurerm_servicebus_queue" "optimization" {
  name         = "optimization"
  namespace_id = azurerm_servicebus_namespace.main.id
}

# ── Key Vault: secrets/connection strings (§Secretos y Configuración) ────────
# RBAC-authorized; the shared managed identity gets read access to secrets.
# No azurerm_key_vault_secret here — creating secrets is a data-plane op that
# needs the runner to hold a KV data role; the wiring we prove is the RBAC grant.

resource "azurerm_key_vault" "main" {
  name                          = local.kv_name
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  tenant_id                     = data.azurerm_client_config.current.tenant_id
  sku_name                      = "standard"
  rbac_authorization_enabled    = true
  purge_protection_enabled      = var.key_vault_purge_protection # smoke: false
  soft_delete_retention_days    = 7
  public_network_access_enabled = true
  tags                          = local.common_tags
}

resource "azurerm_role_assignment" "kv_secrets" {
  scope                = azurerm_key_vault.main.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.app.principal_id
}

# ── AI Search: RAG index over results/KPIs/metadata (§Búsqueda y RAG) ────────

resource "azurerm_search_service" "main" {
  name                          = local.search_name
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  sku                           = var.search_sku
  partition_count               = 1
  replica_count                 = 1
  public_network_access_enabled = true
  tags                          = local.common_tags
}

# ── Microsoft Foundry (best-effort): Azure AI Services account ───────────────
# arquitectura.md's Foundry orchestration layer. azurerm has no first-class
# "Foundry" resource that applies reliably at smoke scale, so we stand it up as
# an Azure AI Services (kind = AIServices) account — the same platform Foundry
# builds on — which yields a real .endpoint for the probe surface. The more
# literal azurerm_ai_foundry + azurerm_ai_foundry_project alternative is noted
# in README-smoke.md.

resource "azurerm_cognitive_account" "foundry" {
  name                          = "${var.name_prefix}-foundry"
  resource_group_name           = azurerm_resource_group.main.name
  location                      = azurerm_resource_group.main.location
  kind                          = "AIServices"
  sku_name                      = var.foundry_sku
  custom_subdomain_name         = "${local.sanitized_prefix}foundry${random_string.suffix.result}"
  public_network_access_enabled = true

  identity {
    type = "SystemAssigned"
  }

  tags = local.common_tags
}

# ── App Service plans + apps (§Frontend, API Backend, API de Chatbot) ────────

resource "azurerm_service_plan" "main" {
  name                = "${var.name_prefix}-plan"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  os_type             = "Linux"
  sku_name            = var.app_service_sku
  tags                = local.common_tags
}

resource "azurerm_linux_web_app" "api" {
  name                      = "${var.name_prefix}-api"
  resource_group_name       = azurerm_resource_group.main.name
  location                  = azurerm_resource_group.main.location
  service_plan_id           = azurerm_service_plan.main.id
  virtual_network_subnet_id = azurerm_subnet.apps.id

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  site_config {
    application_stack {
      python_version = "3.11"
    }
  }

  app_settings = {
    APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.main.connection_string
    KEY_VAULT_URI                         = azurerm_key_vault.main.vault_uri
    SERVICE_BUS_NAMESPACE                 = azurerm_servicebus_namespace.main.name
    STORAGE_ACCOUNT                       = azurerm_storage_account.main.name
    SQL_SERVER_FQDN                       = azurerm_mssql_server.main.fully_qualified_domain_name
    SEARCH_ENDPOINT                       = "https://${local.search_name}.search.windows.net"
    FOUNDRY_ENDPOINT                      = local.foundry_endpoint
    AZURE_CLIENT_ID                       = azurerm_user_assigned_identity.app.client_id
  }

  tags = local.common_tags
}

resource "azurerm_linux_web_app" "chat" {
  name                      = "${var.name_prefix}-chat"
  resource_group_name       = azurerm_resource_group.main.name
  location                  = azurerm_resource_group.main.location
  service_plan_id           = azurerm_service_plan.main.id
  virtual_network_subnet_id = azurerm_subnet.apps.id

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  site_config {
    application_stack {
      python_version = "3.11"
    }
  }

  app_settings = {
    APPLICATIONINSIGHTS_CONNECTION_STRING = azurerm_application_insights.main.connection_string
    KEY_VAULT_URI                         = azurerm_key_vault.main.vault_uri
    SEARCH_ENDPOINT                       = "https://${local.search_name}.search.windows.net"
    FOUNDRY_ENDPOINT                      = local.foundry_endpoint
    AZURE_CLIENT_ID                       = azurerm_user_assigned_identity.app.client_id
  }

  tags = local.common_tags
}

# Frontend static assets (§Frontend Web + Static Web Apps). Free tier = $0.
resource "azurerm_static_web_app" "frontend" {
  name                = "${var.name_prefix}-web"
  resource_group_name = azurerm_resource_group.main.name
  location            = var.location
  sku_tier            = "Free"
  sku_size            = "Free"
  tags                = local.common_tags
}

# ── Azure Functions validator (§Validación de Datos) ─────────────────────────
# Consumption (Y1) plan → scale-to-zero (~$0). Y1 has no VNet integration, so
# the validator is not VNet-joined (a known prod delta, noted in README).

resource "azurerm_service_plan" "functions" {
  name                = "${var.name_prefix}-func-plan"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  os_type             = "Linux"
  sku_name            = "Y1"
  tags                = local.common_tags
}

resource "azurerm_linux_function_app" "validator" {
  name                       = "${var.name_prefix}-validator"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = azurerm_resource_group.main.location
  service_plan_id            = azurerm_service_plan.functions.id
  storage_account_name       = azurerm_storage_account.main.name
  storage_account_access_key = azurerm_storage_account.main.primary_access_key

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  site_config {
    application_stack {
      python_version = "3.11"
    }
    application_insights_connection_string = azurerm_application_insights.main.connection_string
  }

  app_settings = {
    STORAGE_ACCOUNT = azurerm_storage_account.main.name
  }

  tags = local.common_tags
}

# ── Container Apps Job: HiGHS worker (§Worker de Optimización) ───────────────
# Event-driven off the Service Bus queue via a KEDA scaler. Placeholder public
# image so the job is creatable without a private registry.

resource "azurerm_container_app_environment" "main" {
  name                       = "${var.name_prefix}-cae"
  resource_group_name        = azurerm_resource_group.main.name
  location                   = azurerm_resource_group.main.location
  log_analytics_workspace_id = azurerm_log_analytics_workspace.main.id
  tags                       = local.common_tags
}

resource "azurerm_container_app_job" "worker" {
  name                         = "${var.name_prefix}-worker"
  resource_group_name          = azurerm_resource_group.main.name
  location                     = azurerm_resource_group.main.location
  container_app_environment_id = azurerm_container_app_environment.main.id
  replica_timeout_in_seconds   = 1800
  replica_retry_limit          = 1

  event_trigger_config {
    parallelism              = 1
    replica_completion_count = 1

    scale {
      min_executions              = 0
      max_executions              = 5
      polling_interval_in_seconds = 30

      rules {
        name             = "servicebus-queue"
        custom_rule_type = "azure-servicebus"
        metadata = {
          queueName    = azurerm_servicebus_queue.optimization.name
          namespace    = azurerm_servicebus_namespace.main.name
          messageCount = "5"
        }
        authentication {
          secret_name       = "sb-connection"
          trigger_parameter = "connection"
        }
      }
    }
  }

  secret {
    name  = "sb-connection"
    value = azurerm_servicebus_namespace.main.default_primary_connection_string
  }

  template {
    container {
      name   = "worker"
      image  = "mcr.microsoft.com/k8se/quickstart-jobs:latest"
      cpu    = var.container_job_cpu
      memory = var.container_job_memory
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.app.id]
  }

  tags = local.common_tags
}

# ── Private Endpoints (§VNet / Private Endpoints — 5 PEs) ────────────────────
# Blob, SQL, Key Vault, AI Search, Foundry. (A Service Bus PE needs Premium tier
# and is excluded to keep the smoke run in budget — documented in README.)
# No private DNS zones at smoke scale: the endpoints prove the network shape;
# name resolution across them is a production concern.

resource "azurerm_private_endpoint" "blob" {
  name                = "${var.name_prefix}-pe-blob"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  subnet_id           = azurerm_subnet.private_endpoints.id

  private_service_connection {
    name                           = "blob"
    private_connection_resource_id = azurerm_storage_account.main.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  tags = local.common_tags
}

resource "azurerm_private_endpoint" "sql" {
  name                = "${var.name_prefix}-pe-sql"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  subnet_id           = azurerm_subnet.private_endpoints.id

  private_service_connection {
    name                           = "sql"
    private_connection_resource_id = azurerm_mssql_server.main.id
    subresource_names              = ["sqlServer"]
    is_manual_connection           = false
  }

  tags = local.common_tags
}

resource "azurerm_private_endpoint" "keyvault" {
  name                = "${var.name_prefix}-pe-kv"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  subnet_id           = azurerm_subnet.private_endpoints.id

  private_service_connection {
    name                           = "vault"
    private_connection_resource_id = azurerm_key_vault.main.id
    subresource_names              = ["vault"]
    is_manual_connection           = false
  }

  tags = local.common_tags
}

resource "azurerm_private_endpoint" "search" {
  name                = "${var.name_prefix}-pe-search"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  subnet_id           = azurerm_subnet.private_endpoints.id

  private_service_connection {
    name                           = "searchService"
    private_connection_resource_id = azurerm_search_service.main.id
    subresource_names              = ["searchService"]
    is_manual_connection           = false
  }

  tags = local.common_tags
}

resource "azurerm_private_endpoint" "foundry" {
  name                = "${var.name_prefix}-pe-foundry"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  subnet_id           = azurerm_subnet.private_endpoints.id

  private_service_connection {
    name                           = "account"
    private_connection_resource_id = azurerm_cognitive_account.foundry.id
    subresource_names              = ["account"]
    is_manual_connection           = false
  }

  tags = local.common_tags
}

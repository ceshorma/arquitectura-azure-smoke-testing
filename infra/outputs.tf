# outputs.tf — the probe surface. Assertions and az/curl probes can only see
# what the module outputs; if a smoke claim needs it, it is exported here.

output "resource_group_name" {
  value = azurerm_resource_group.main.name
}

output "api_default_hostname" {
  description = "API App Service host (no scheme). Default page answers 200 over TLS even with no app code deployed."
  value       = azurerm_linux_web_app.api.default_hostname
}

output "chat_default_hostname" {
  value = azurerm_linux_web_app.chat.default_hostname
}

output "static_web_app_url" {
  value = azurerm_static_web_app.frontend.default_host_name
}

output "function_app_hostname" {
  value = azurerm_linux_function_app.validator.default_hostname
}

output "storage_account_name" {
  value = azurerm_storage_account.main.name
}

output "blob_endpoint" {
  value = azurerm_storage_account.main.primary_blob_endpoint
}

output "sql_server_name" {
  value = azurerm_mssql_server.main.name
}

output "sql_server_fqdn" {
  value = azurerm_mssql_server.main.fully_qualified_domain_name
}

output "servicebus_namespace" {
  value = azurerm_servicebus_namespace.main.name
}

output "queue_name" {
  value = azurerm_servicebus_queue.optimization.name
}

output "container_job_name" {
  value = azurerm_container_app_job.worker.name
}

output "key_vault_name" {
  value = azurerm_key_vault.main.name
}

output "key_vault_uri" {
  value = azurerm_key_vault.main.vault_uri
}

output "search_service_name" {
  value = azurerm_search_service.main.name
}

output "search_endpoint" {
  value = "https://${azurerm_search_service.main.name}.search.windows.net"
}

output "foundry_endpoint" {
  value = azurerm_cognitive_account.foundry.endpoint
}

output "managed_identity_id" {
  value = azurerm_user_assigned_identity.app.id
}

output "managed_identity_client_id" {
  value = azurerm_user_assigned_identity.app.client_id
}

output "app_insights_connection_string" {
  value     = azurerm_application_insights.main.connection_string
  sensitive = true
}

variable "prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "pe_subnet_id" { type = string }
variable "func_subnet_id" { type = string }
variable "aca_subnet_id" { type = string }
variable "private_dns_zone_ids" { type = map(string) }
variable "log_analytics_workspace_id" { type = string }
variable "app_insights_connection_string" {
  type      = string
  sensitive = true
}
variable "tags" { type = map(string) }

variable "servicebus_sku" {
  type = string
  validation {
    condition     = contains(["Standard", "Premium"], var.servicebus_sku)
    error_message = "servicebus_sku must be Standard or Premium."
  }
}

variable "internal_api_image" {
  type    = string
  default = "mcr.microsoft.com/k8se/quickstart:latest"
}

output "servicebus_namespace" { value = azurerm_servicebus_namespace.this.name }
output "servicebus_namespace_id" { value = azurerm_servicebus_namespace.this.id }
output "orders_queue_name" { value = azurerm_servicebus_queue.orders.name }
output "function_app_name" { value = azurerm_function_app_flex_consumption.orders.name }
output "container_app_fqdn" { value = azurerm_container_app.internal_api.latest_revision_fqdn }

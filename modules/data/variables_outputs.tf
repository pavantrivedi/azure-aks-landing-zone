variable "prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "pe_subnet_id" { type = string }
variable "postgres_subnet_id" { type = string }
variable "private_dns_zone_ids" { type = map(string) }
variable "log_analytics_workspace_id" { type = string }
variable "tags" { type = map(string) }

variable "db_admin_group_object_id" {
  description = "Entra ID group that administers PostgreSQL. Applications get their own roles via managed identity."
  type        = string
}

variable "db_admin_group_name" { type = string }

variable "postgres_sku" {
  description = "Burstable (B_*) cannot run HA, so prod must use General Purpose or Memory Optimized."
  type        = string
}

variable "postgres_storage_mb" {
  type    = number
  default = 65536
}

variable "postgres_ha" { type = bool }
variable "postgres_geo_backup" { type = bool }

output "key_vault_id" { value = azurerm_key_vault.this.id }
output "key_vault_uri" { value = azurerm_key_vault.this.vault_uri }
output "postgres_id" { value = azurerm_postgresql_flexible_server.this.id }
output "postgres_fqdn" { value = azurerm_postgresql_flexible_server.this.fqdn }

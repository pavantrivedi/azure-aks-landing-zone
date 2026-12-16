variable "prefix" { type = string }
variable "location" { type = string }
variable "resource_group_name" { type = string }
variable "resource_group_id" { type = string }
variable "vnet_id" { type = string }
variable "aks_subnet_id" { type = string }
variable "appgw_subnet_id" { type = string }
variable "log_analytics_workspace_id" { type = string }
variable "tags" { type = map(string) }

variable "kubernetes_version" {
  type    = string
  default = null # null = latest GA version the region offers
}

variable "sku_tier" {
  description = "Free for dev, Standard (uptime SLA) for prod."
  type        = string
  default     = "Standard"
}

variable "private_cluster" { type = bool }

variable "api_authorized_ip_ranges" {
  description = "Only used when the API server is public (dev)."
  type        = list(string)
  default     = []
}

variable "admin_group_object_ids" {
  description = "Entra ID groups that get cluster-admin through Azure RBAC."
  type        = list(string)
}

variable "acr_public_access" {
  type    = bool
  default = false
}

variable "waf_mode" {
  type    = string
  default = "Prevention"
  validation {
    condition     = contains(["Detection", "Prevention"], var.waf_mode)
    error_message = "waf_mode must be Detection or Prevention."
  }
}

variable "appgw_min_capacity" {
  type    = number
  default = 1
}

variable "system_vm_size" {
  type    = string
  default = "Standard_D4ds_v5"
}

variable "user_vm_size" {
  type    = string
  default = "Standard_D4ds_v5"
}

variable "system_min_count" {
  type    = number
  default = 2
}

variable "system_max_count" {
  type    = number
  default = 3
}

variable "user_min_count" {
  type    = number
  default = 1
}

variable "user_max_count" {
  type    = number
  default = 5
}

output "cluster_id" { value = azurerm_kubernetes_cluster.this.id }
output "cluster_name" { value = azurerm_kubernetes_cluster.this.name }
output "oidc_issuer_url" { value = azurerm_kubernetes_cluster.this.oidc_issuer_url }
output "acr_login_server" { value = azurerm_container_registry.this.login_server }
output "appgw_public_ip" { value = azurerm_public_ip.appgw.ip_address }

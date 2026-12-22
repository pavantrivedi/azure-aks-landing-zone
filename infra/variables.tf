variable "subscription_id" { type = string }

variable "env" {
  type = string
  validation {
    condition     = contains(["dev", "qa", "uat", "prod"], var.env)
    error_message = "env must be dev, qa, uat or prod."
  }
}

variable "workload" {
  type    = string
  default = "orders"
}

variable "location" {
  type    = string
  default = "centralindia"
}

variable "tags" {
  description = "Must include owner and cost-center; Azure Policy rejects resources without them."
  type        = map(string)
}

variable "hub_cidr" { type = string }
variable "spoke_cidr" { type = string }
variable "ingress_allowed_cidrs" { type = list(string) }

variable "platform_admin_group_object_id" { type = string }
variable "platform_admin_group_name" { type = string }
variable "oncall_emails" { type = list(string) }

variable "aks_sku_tier" { type = string }
variable "aks_private_cluster" { type = bool }
variable "aks_api_authorized_ip_ranges" {
  type    = list(string)
  default = []
}
variable "aks_system_min_count" { type = number }
variable "aks_user_max_count" { type = number }
variable "aks_policy_effect" { type = string }

variable "waf_mode" { type = string }
variable "appgw_min_capacity" { type = number }

variable "postgres_sku" { type = string }
variable "postgres_ha" { type = bool }
variable "postgres_geo_backup" { type = bool }

variable "servicebus_sku" { type = string }

variable "log_retention_days" { type = number }

variable "log_daily_quota_gb" {
  description = "Log Analytics daily ingestion cap in GB, or -1 for none. Ingestion stops until the daily reset when it is hit."
  type        = number
  validation {
    condition     = var.log_daily_quota_gb == -1 || var.log_daily_quota_gb > 0
    error_message = "log_daily_quota_gb must be -1 (no cap) or a positive number of GB."
  }
}
variable "monthly_budget" { type = number }
variable "budget_start_date" { type = string }

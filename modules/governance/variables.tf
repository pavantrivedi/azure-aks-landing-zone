variable "prefix" { type = string }
variable "resource_group_id" { type = string }
variable "allowed_locations" { type = list(string) }

variable "required_tags" {
  type    = list(string)
  default = ["env", "owner", "cost-center"]
}

variable "aks_policy_effect" {
  description = "Audit in dev, Deny in prod."
  type        = string
}

variable "monthly_budget" {
  description = "In the billing currency of the subscription."
  type        = number
}

variable "budget_start_date" {
  description = "First day of a month, RFC3339, e.g. 2027-01-01T00:00:00Z."
  type        = string
}

variable "budget_contact_emails" { type = list(string) }

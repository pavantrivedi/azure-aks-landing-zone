# Dev: cheap, public API server limited to known IPs, WAF in detection mode, policies audit only.
env      = "dev"
location = "centralindia"
tags     = { owner = "platform-team", cost-center = "cc-1001" }

hub_cidr              = "10.10.0.0/16"
spoke_cidr            = "10.11.0.0/16"
ingress_allowed_cidrs = ["0.0.0.0/0"]

aks_sku_tier                 = "Free"
aks_private_cluster          = false
aks_api_authorized_ip_ranges = ["203.0.113.10/32"] # replace with your office or VPN egress IP
aks_system_min_count         = 1
aks_user_max_count           = 3
aks_policy_effect            = "Audit"

waf_mode           = "Detection"
appgw_min_capacity = 0

postgres_sku        = "B_Standard_B2s"
postgres_ha         = false
postgres_geo_backup = false

servicebus_sku     = "Standard"
log_retention_days = 30
log_daily_quota_gb = 5
monthly_budget     = 300
budget_start_date  = "2027-01-01T00:00:00Z"

# subscription_id, platform_admin_group_object_id, platform_admin_group_name and oncall_emails
# come from pipeline variables (TF_VAR_*), not from this file.

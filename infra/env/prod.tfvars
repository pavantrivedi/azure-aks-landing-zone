# Prod: private API server, zone-redundant everything, WAF blocking, policies enforced.
env      = "prod"
location = "centralindia"
tags     = { owner = "platform-team", cost-center = "cc-1001" }

hub_cidr              = "10.20.0.0/16"
spoke_cidr            = "10.21.0.0/16"
ingress_allowed_cidrs = ["0.0.0.0/0"] # narrow to Front Door's AzureFrontDoor.Backend tag when it is added

aks_sku_tier         = "Standard"
aks_private_cluster  = true
aks_system_min_count = 3
aks_user_max_count   = 10
aks_policy_effect    = "Deny"

waf_mode           = "Prevention"
appgw_min_capacity = 2

postgres_sku        = "GP_Standard_D4ds_v5"
postgres_ha         = true
postgres_geo_backup = true

servicebus_sku     = "Premium"
log_retention_days = 90
log_daily_quota_gb = 50 # cost backstop: at the cap, logs drop until the daily reset, so keep it well above normal ingestion
monthly_budget     = 2500
budget_start_date  = "2027-01-01T00:00:00Z"

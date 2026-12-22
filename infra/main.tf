terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }

  # Partial config: pass env/<env>.backend.hcl at init time.
  # State lives in a storage account reached with Entra ID, not account keys.
  backend "azurerm" {}
}

provider "azurerm" {
  subscription_id     = var.subscription_id
  storage_use_azuread = true

  features {
    key_vault {
      purge_soft_delete_on_destroy = false
    }
    resource_group {
      prevent_deletion_if_contains_resources = true
    }
  }
}

locals {
  prefix = "${var.workload}-${var.env}"
  tags = merge(var.tags, {
    env        = var.env
    workload   = var.workload
    managed-by = "terraform"
  })
}

# ---------- Resource groups: one for shared hub pieces, one for the workload ----------

resource "azurerm_resource_group" "hub" {
  name     = "rg-${local.prefix}-hub"
  location = var.location
  tags     = local.tags
}

resource "azurerm_resource_group" "spoke" {
  name     = "rg-${local.prefix}-workload"
  location = var.location
  tags     = local.tags
}

# ---------- Modules ----------

module "monitoring" {
  source              = "../modules/monitoring"
  prefix              = local.prefix
  location            = var.location
  resource_group_name = azurerm_resource_group.spoke.name
  oncall_emails       = var.oncall_emails
  retention_days      = var.log_retention_days
  daily_quota_gb      = var.log_daily_quota_gb
  tags                = local.tags
}

module "network" {
  source                    = "../modules/network"
  prefix                    = local.prefix
  location                  = var.location
  hub_resource_group_name   = azurerm_resource_group.hub.name
  spoke_resource_group_name = azurerm_resource_group.spoke.name
  hub_cidr                  = var.hub_cidr
  spoke_cidr                = var.spoke_cidr
  ingress_allowed_cidrs     = var.ingress_allowed_cidrs
  tags                      = local.tags
}

module "aks" {
  source                     = "../modules/aks"
  prefix                     = local.prefix
  location                   = var.location
  resource_group_name        = azurerm_resource_group.spoke.name
  resource_group_id          = azurerm_resource_group.spoke.id
  vnet_id                    = module.network.spoke_vnet_id
  aks_subnet_id              = module.network.subnet_ids["aks"]
  appgw_subnet_id            = module.network.subnet_ids["appgw"]
  log_analytics_workspace_id = module.monitoring.workspace_id
  sku_tier                   = var.aks_sku_tier
  private_cluster            = var.aks_private_cluster
  api_authorized_ip_ranges   = var.aks_api_authorized_ip_ranges
  admin_group_object_ids     = [var.platform_admin_group_object_id]
  waf_mode                   = var.waf_mode
  appgw_min_capacity         = var.appgw_min_capacity
  system_min_count           = var.aks_system_min_count
  user_max_count             = var.aks_user_max_count
  tags                       = local.tags
}

module "data" {
  source                     = "../modules/data"
  prefix                     = local.prefix
  location                   = var.location
  resource_group_name        = azurerm_resource_group.spoke.name
  pe_subnet_id               = module.network.subnet_ids["pe"]
  postgres_subnet_id         = module.network.subnet_ids["postgres"]
  private_dns_zone_ids       = module.network.private_dns_zone_ids
  log_analytics_workspace_id = module.monitoring.workspace_id
  db_admin_group_object_id   = var.platform_admin_group_object_id
  db_admin_group_name        = var.platform_admin_group_name
  postgres_sku               = var.postgres_sku
  postgres_ha                = var.postgres_ha
  postgres_geo_backup        = var.postgres_geo_backup
  tags                       = local.tags

  # The PostgreSQL private DNS zone must be linked to the VNet before the server is created.
  depends_on = [module.network]
}

module "messaging" {
  source                         = "../modules/messaging"
  prefix                         = local.prefix
  location                       = var.location
  resource_group_name            = azurerm_resource_group.spoke.name
  pe_subnet_id                   = module.network.subnet_ids["pe"]
  func_subnet_id                 = module.network.subnet_ids["func"]
  aca_subnet_id                  = module.network.subnet_ids["aca"]
  private_dns_zone_ids           = module.network.private_dns_zone_ids
  log_analytics_workspace_id     = module.monitoring.workspace_id
  app_insights_connection_string = module.monitoring.app_insights_connection_string
  servicebus_sku                 = var.servicebus_sku
  tags                           = local.tags
}

module "governance" {
  source                = "../modules/governance"
  prefix                = local.prefix
  resource_group_id     = azurerm_resource_group.spoke.id
  allowed_locations     = [var.location]
  aks_policy_effect     = var.aks_policy_effect
  monthly_budget        = var.monthly_budget
  budget_start_date     = var.budget_start_date
  budget_contact_emails = var.oncall_emails
}

# ---------- Alerts ----------

resource "azurerm_monitor_metric_alert" "aks_node_cpu" {
  name                = "alert-${local.prefix}-aks-node-cpu"
  resource_group_name = azurerm_resource_group.spoke.name
  scopes              = [module.aks.cluster_id]
  description         = "Node CPU above 80% for 15 minutes. Runbook: docs/runbook.md#aks-node-cpu"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.ContainerService/managedClusters"
    metric_name      = "node_cpu_usage_percentage"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 80
  }

  action {
    action_group_id = module.monitoring.action_group_id
  }
}

resource "azurerm_monitor_metric_alert" "postgres_cpu" {
  name                = "alert-${local.prefix}-psql-cpu"
  resource_group_name = azurerm_resource_group.spoke.name
  scopes              = [module.data.postgres_id]
  description         = "PostgreSQL CPU above 85% for 15 minutes. Runbook: docs/runbook.md#postgresql-cpu"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.DBforPostgreSQL/flexibleServers"
    metric_name      = "cpu_percent"
    aggregation      = "Average"
    operator         = "GreaterThan"
    threshold        = 85
  }

  action {
    action_group_id = module.monitoring.action_group_id
  }
}

# Any message in the orders dead-letter queue means the Function gave up on it
# after max_delivery_count attempts, or it expired. Each one needs a look.
resource "azurerm_monitor_metric_alert" "servicebus_dead_letters" {
  name                = "alert-${local.prefix}-sb-dead-letters"
  resource_group_name = azurerm_resource_group.spoke.name
  scopes              = [module.messaging.servicebus_namespace_id]
  description         = "Messages in the orders dead-letter queue. Runbook: docs/runbook.md#messages-piling-up-in-the-dead-letter-queue"
  severity            = 2
  frequency           = "PT5M"
  window_size         = "PT15M"
  tags                = local.tags

  criteria {
    metric_namespace = "Microsoft.ServiceBus/namespaces"
    metric_name      = "DeadletteredMessages"
    aggregation      = "Maximum"
    operator         = "GreaterThan"
    threshold        = 0

    dimension {
      name     = "EntityName"
      operator = "Include"
      values   = [module.messaging.orders_queue_name]
    }
  }

  action {
    action_group_id = module.monitoring.action_group_id
  }
}

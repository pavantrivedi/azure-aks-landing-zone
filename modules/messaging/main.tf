# Event-driven path: producers drop messages on Service Bus, an Azure Function consumes them,
# and Container Apps host small internal APIs that don't justify a place on AKS.
# No connection strings or keys anywhere: every hop uses a managed identity.

terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }
}

locals {
  premium = var.servicebus_sku == "Premium"
}

# ---------- Service Bus ----------

resource "azurerm_servicebus_namespace" "this" {
  #checkov:skip=CKV_AZURE_201:Microsoft-managed keys; CMK only where a compliance regime requires it
  #checkov:skip=CKV_AZURE_199:Double encryption needs CMK, same reason as above
  #checkov:skip=CKV_AZURE_204:Public access is on only for the Standard tier (dev), which cannot take private endpoints; local auth is off
  name                          = "sb-${var.prefix}"
  location                      = var.location
  resource_group_name           = var.resource_group_name
  sku                           = var.servicebus_sku
  capacity                      = local.premium ? 1 : 0
  premium_messaging_partitions  = local.premium ? 1 : 0
  local_auth_enabled            = false # Entra ID only, no SAS keys
  public_network_access_enabled = !local.premium
  minimum_tls_version           = "1.2"
  tags                          = var.tags

  identity {
    type = "SystemAssigned"
  }
}

resource "azurerm_servicebus_queue" "orders" {
  name                                 = "orders"
  namespace_id                         = azurerm_servicebus_namespace.this.id
  max_delivery_count                   = 10
  dead_lettering_on_message_expiration = true
  lock_duration                        = "PT1M"
  default_message_ttl                  = "P7D"
}

# Private endpoints on Service Bus need the Premium tier, so dev (Standard) stays public but key-less.
resource "azurerm_private_endpoint" "sb" {
  count               = local.premium ? 1 : 0
  name                = "pe-${var.prefix}-sb"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.pe_subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = "sb"
    private_connection_resource_id = azurerm_servicebus_namespace.this.id
    subresource_names              = ["namespace"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [var.private_dns_zone_ids["servicebus"]]
  }
}

# ---------- Function App (Service Bus consumer) ----------

resource "azurerm_storage_account" "func" {
  #checkov:skip=CKV_AZURE_206:ZRS is replicated across zones; this account only holds Function deployment packages
  #checkov:skip=CKV_AZURE_33:Queue service is not used for data; access is audited through diagnostic settings
  #checkov:skip=CKV2_AZURE_1:Holds deployment packages only, no business data
  name                            = substr(replace("stfn${var.prefix}", "-", ""), 0, 24)
  location                        = var.location
  resource_group_name             = var.resource_group_name
  account_tier                    = "Standard"
  account_replication_type        = "ZRS"
  min_tls_version                 = "TLS1_2"
  shared_access_key_enabled       = false # the Function host authenticates with its identity
  allow_nested_items_to_be_public = false
  public_network_access           = "Disabled"
  tags                            = var.tags

  network_rules {
    default_action = "Deny"
    bypass         = ["AzureServices"]
  }

  blob_properties {
    versioning_enabled = true
    delete_retention_policy {
      days = 7
    }
    container_delete_retention_policy {
      days = 7
    }
  }
}

resource "azurerm_private_endpoint" "func_blob" {
  name                = "pe-${var.prefix}-func-blob"
  location            = var.location
  resource_group_name = var.resource_group_name
  subnet_id           = var.pe_subnet_id
  tags                = var.tags

  private_service_connection {
    name                           = "blob"
    private_connection_resource_id = azurerm_storage_account.func.id
    subresource_names              = ["blob"]
    is_manual_connection           = false
  }

  private_dns_zone_group {
    name                 = "default"
    private_dns_zone_ids = [var.private_dns_zone_ids["blob"]]
  }
}

resource "azurerm_storage_container" "deploy" {
  #checkov:skip=CKV2_AZURE_21:Read logging comes from the storage account diagnostic setting, not per container
  name                  = "deployments"
  storage_account_id    = azurerm_storage_account.func.id # management plane, works with public access off
  container_access_type = "private"
}

resource "azurerm_service_plan" "func" {
  #checkov:skip=CKV_AZURE_225:Flex Consumption manages instance placement itself
  #checkov:skip=CKV_AZURE_212:Flex Consumption scales per event; set always_ready on the function if a warm instance is needed
  name                = "asp-${var.prefix}-func"
  location            = var.location
  resource_group_name = var.resource_group_name
  os_type             = "Linux"
  sku_name            = "FC1" # Flex Consumption: scale to zero, VNet integration, identity-only storage
  tags                = var.tags
}

resource "azurerm_function_app_flex_consumption" "orders" {
  name                = "func-${var.prefix}-orders"
  location            = var.location
  resource_group_name = var.resource_group_name
  service_plan_id     = azurerm_service_plan.func.id
  tags                = var.tags

  storage_container_type      = "blobContainer"
  storage_container_endpoint  = "${azurerm_storage_account.func.primary_blob_endpoint}${azurerm_storage_container.deploy.name}"
  storage_authentication_type = "SystemAssignedIdentity"

  runtime_name           = "python"
  runtime_version        = "3.11"
  maximum_instance_count = 40
  instance_memory_in_mb  = 2048

  virtual_network_subnet_id     = var.func_subnet_id
  public_network_access_enabled = false
  https_only                    = true

  identity {
    type = "SystemAssigned"
  }

  site_config {
    application_insights_connection_string = var.app_insights_connection_string
  }

  app_settings = {
    # Identity-based connections: the runtime reads <name>__accountName / __fullyQualifiedNamespace.
    "AzureWebJobsStorage__accountName"              = azurerm_storage_account.func.name
    "ServiceBusConnection__fullyQualifiedNamespace" = "${azurerm_servicebus_namespace.this.name}.servicebus.windows.net"
  }
}

locals {
  func_roles = {
    blob  = { scope = azurerm_storage_account.func.id, role = "Storage Blob Data Owner" }
    queue = { scope = azurerm_storage_account.func.id, role = "Storage Queue Data Contributor" }
    table = { scope = azurerm_storage_account.func.id, role = "Storage Table Data Contributor" }
    sb    = { scope = azurerm_servicebus_queue.orders.id, role = "Azure Service Bus Data Receiver" }
  }
}

resource "azurerm_role_assignment" "func" {
  for_each             = local.func_roles
  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = azurerm_function_app_flex_consumption.orders.identity[0].principal_id
}

# ---------- Container Apps (internal only) ----------

resource "azurerm_container_app_environment" "this" {
  name                           = "cae-${var.prefix}"
  location                       = var.location
  resource_group_name            = var.resource_group_name
  log_analytics_workspace_id     = var.log_analytics_workspace_id
  infrastructure_subnet_id       = var.aca_subnet_id
  internal_load_balancer_enabled = true
  zone_redundancy_enabled        = true
  tags                           = var.tags

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }
}

resource "azurerm_user_assigned_identity" "api" {
  name                = "id-${var.prefix}-internal-api"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

# This identity can publish to the queue the Function reads from.
resource "azurerm_role_assignment" "api_sender" {
  scope                = azurerm_servicebus_queue.orders.id
  role_definition_name = "Azure Service Bus Data Sender"
  principal_id         = azurerm_user_assigned_identity.api.principal_id
}

resource "azurerm_container_app" "internal_api" {
  name                         = "ca-${var.prefix}-internal-api"
  container_app_environment_id = azurerm_container_app_environment.this.id
  resource_group_name          = var.resource_group_name
  revision_mode                = "Multiple" # lets us split traffic between revisions for canary releases
  workload_profile_name        = "Consumption"
  tags                         = var.tags

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.api.id]
  }

  template {
    min_replicas = 1
    max_replicas = 5

    container {
      name   = "api"
      image  = var.internal_api_image
      cpu    = 0.25
      memory = "0.5Gi"

      env {
        name  = "SERVICEBUS_NAMESPACE"
        value = "${azurerm_servicebus_namespace.this.name}.servicebus.windows.net"
      }
      env {
        name  = "AZURE_CLIENT_ID"
        value = azurerm_user_assigned_identity.api.client_id
      }

      liveness_probe {
        transport = "HTTP"
        port      = 80
        path      = "/"
      }
    }

    http_scale_rule {
      name                = "http"
      concurrent_requests = "50"
    }
  }

  ingress {
    external_enabled = false
    target_port      = 80

    traffic_weight {
      latest_revision = true
      percentage      = 100
    }
  }
}

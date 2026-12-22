# AKS behind Application Gateway (WAF v2) using the AGIC add-on.
# Entra ID auth with Azure RBAC, local accounts off, workload identity on,
# autoscaling system and user pools across three zones, and a fixed upgrade window.

terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.16"
    }
  }
}

data "azurerm_client_config" "current" {}

# ---------- Container registry ----------

resource "azurerm_container_registry" "this" {
  #checkov:skip=CKV_AZURE_165:Single-region design; add georeplications when a second region exists
  #checkov:skip=CKV_AZURE_166:Image scanning runs in CI (Trivy) before push and in Defender for Containers
  #checkov:skip=CKV_AZURE_164:Docker Content Trust is retired in ACR and azurerm 5 removed trust_policy_enabled; sign images with Notation instead
  name                          = replace("acr${var.prefix}", "-", "")
  location                      = var.location
  resource_group_name           = var.resource_group_name
  sku                           = "Premium" # needed for private endpoints and retention policies
  admin_enabled                 = false
  public_network_access_enabled = var.acr_public_access
  zone_redundancy_enabled       = true
  tags                          = var.tags

  retention_policy_in_days = 30
  data_endpoint_enabled    = true
}

# ---------- Application Gateway (WAF v2) ----------

resource "azurerm_public_ip" "appgw" {
  name                = "pip-${var.prefix}-appgw"
  location            = var.location
  resource_group_name = var.resource_group_name
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = ["1", "2", "3"]
  tags                = var.tags
}

resource "azurerm_web_application_firewall_policy" "this" {
  name                = "waf-${var.prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags

  policy_settings {
    enabled = true
    mode    = var.waf_mode # Detection in dev while tuning rules, Prevention in prod
  }

  managed_rules {
    managed_rule_set {
      type    = "OWASP"
      version = "3.2"
    }
    managed_rule_set {
      type    = "Microsoft_BotManagerRuleSet"
      version = "1.0"
    }
  }
}

locals {
  gw = {
    ip_config = "gw-ip"
    frontend  = "fe-public"
    port      = "fe-port-80"
    pool      = "default-pool"
    settings  = "default-settings"
    listener  = "default-listener"
    rule      = "default-rule"
  }
}

resource "azurerm_application_gateway" "this" {
  #checkov:skip=CKV_AZURE_217:Placeholder HTTP listener only; AGIC replaces it with HTTPS listeners from Ingress objects
  name                = "agw-${var.prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  zones               = ["1", "2", "3"]
  firewall_policy_id  = azurerm_web_application_firewall_policy.this.id
  tags                = var.tags

  ssl_policy {
    policy_type = "Predefined"
    policy_name = "AppGwSslPolicy20220101S" # TLS 1.2+ only
  }

  sku {
    name = "WAF_v2"
    tier = "WAF_v2"
  }

  autoscale_configuration {
    min_capacity = var.appgw_min_capacity
    max_capacity = 5
  }

  gateway_ip_configuration {
    name      = local.gw.ip_config
    subnet_id = var.appgw_subnet_id
  }

  frontend_ip_configuration {
    name                 = local.gw.frontend
    public_ip_address_id = azurerm_public_ip.appgw.id
  }

  frontend_port {
    name = local.gw.port
    port = 80
  }

  backend_address_pool {
    name = local.gw.pool
  }

  backend_http_settings {
    name                  = local.gw.settings
    cookie_based_affinity = "Disabled"
    port                  = 80
    protocol              = "Http"
    request_timeout       = 30
  }

  http_listener {
    name                           = local.gw.listener
    frontend_ip_configuration_name = local.gw.frontend
    frontend_port_name             = local.gw.port
    protocol                       = "Http"
  }

  request_routing_rule {
    name                       = local.gw.rule
    rule_type                  = "Basic"
    http_listener_name         = local.gw.listener
    backend_address_pool_name  = local.gw.pool
    backend_http_settings_name = local.gw.settings
    priority                   = 100
  }

  # AGIC owns listeners, pools and rules once Ingress objects exist in the cluster.
  # The placeholder above only exists because the API needs one of each to create the gateway.
  lifecycle {
    ignore_changes = [
      backend_address_pool, backend_http_settings, frontend_port, http_listener,
      probe, redirect_configuration, request_routing_rule, ssl_certificate, tags, url_path_map,
    ]
  }
}

# ---------- Cluster identity ----------

resource "azurerm_user_assigned_identity" "aks" {
  name                = "id-${var.prefix}-aks"
  location            = var.location
  resource_group_name = var.resource_group_name
  tags                = var.tags
}

resource "azurerm_role_assignment" "aks_network" {
  scope                = var.vnet_id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_user_assigned_identity.aks.principal_id
}

# ---------- Cluster ----------

resource "azurerm_kubernetes_cluster" "this" {
  #checkov:skip=CKV_AZURE_117:Platform-managed keys plus encryption at host; a CMK disk encryption set is a compliance-driven add-on
  name                = "aks-${var.prefix}"
  location            = var.location
  resource_group_name = var.resource_group_name
  dns_prefix          = "aks-${var.prefix}"
  kubernetes_version  = var.kubernetes_version
  sku_tier            = var.sku_tier
  tags                = var.tags

  private_cluster_enabled   = var.private_cluster
  local_account_disabled    = true
  oidc_issuer_enabled       = true
  workload_identity_enabled = true
  azure_policy_enabled      = true

  # Node pools below are managed explicitly, not by node auto-provisioning.
  node_provisioning_profile {
    mode = "Manual"
  }

  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"

  maintenance_window_auto_upgrade {
    frequency   = "Weekly"
    interval    = 1
    duration    = 4
    day_of_week = "Sunday"
    start_time  = "02:00"
    utc_offset  = "+05:30"
  }

  dynamic "api_server_access_profile" {
    for_each = var.private_cluster ? [] : [1]
    content {
      authorized_ip_ranges = var.api_authorized_ip_ranges
    }
  }

  default_node_pool {
    name                         = "system"
    vm_size                      = var.system_vm_size
    vnet_subnet_id               = var.aks_subnet_id
    zones                        = ["1", "2", "3"]
    auto_scaling_enabled         = true
    min_count                    = var.system_min_count
    max_count                    = var.system_max_count
    max_pods                     = 50
    os_disk_type                 = "Ephemeral"
    os_disk_size_gb              = 64
    only_critical_addons_enabled = true
    host_encryption_enabled      = true
    temporary_name_for_rotation  = "systemtmp"

    upgrade_settings {
      max_surge = "33%"
    }
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [azurerm_user_assigned_identity.aks.id]
  }

  azure_active_directory_role_based_access_control {
    tenant_id              = data.azurerm_client_config.current.tenant_id
    azure_rbac_enabled     = true
    admin_group_object_ids = var.admin_group_object_ids
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_policy      = "cilium"
    network_data_plane  = "cilium"
    load_balancer_sku   = "standard"
    outbound_type       = "loadBalancer"
  }

  ingress_application_gateway {
    gateway_id = azurerm_application_gateway.this.id
  }

  key_vault_secrets_provider {
    secret_rotation_enabled  = true
    secret_rotation_interval = "5m"
  }

  oms_agent {
    log_analytics_workspace_id      = var.log_analytics_workspace_id
    msi_auth_for_monitoring_enabled = true
  }

  monitor_metrics {}

  depends_on = [azurerm_role_assignment.aks_network]
}

resource "azurerm_kubernetes_cluster_node_pool" "user" {
  name                    = "user"
  kubernetes_cluster_id   = azurerm_kubernetes_cluster.this.id
  vm_size                 = var.user_vm_size
  vnet_subnet_id          = var.aks_subnet_id
  zones                   = ["1", "2", "3"]
  auto_scaling_enabled    = true
  min_count               = var.user_min_count
  max_count               = var.user_max_count
  max_pods                = 50
  os_disk_type            = "Ephemeral"
  os_disk_size_gb         = 64
  mode                    = "User"
  host_encryption_enabled = true
  tags                    = var.tags

  upgrade_settings {
    max_surge = "33%"
  }
}

# ---------- Role assignments the add-ons need ----------

resource "azurerm_role_assignment" "kubelet_acr_pull" {
  scope                            = azurerm_container_registry.this.id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}

locals {
  agic_principal = azurerm_kubernetes_cluster.this.ingress_application_gateway[0].ingress_application_gateway_identity[0].object_id
}

resource "azurerm_role_assignment" "agic_gateway" {
  scope                = azurerm_application_gateway.this.id
  role_definition_name = "Contributor"
  principal_id         = local.agic_principal
}

resource "azurerm_role_assignment" "agic_rg_reader" {
  scope                = var.resource_group_id
  role_definition_name = "Reader"
  principal_id         = local.agic_principal
}

resource "azurerm_role_assignment" "agic_subnet" {
  scope                = var.appgw_subnet_id
  role_definition_name = "Network Contributor"
  principal_id         = local.agic_principal
}

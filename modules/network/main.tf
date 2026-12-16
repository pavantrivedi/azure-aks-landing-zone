# Hub-and-spoke network.
# The hub holds shared private DNS zones; the spoke holds the workload subnets.
# Every PaaS service in the spoke is reached over a private endpoint or VNet integration.

terraform {
  required_version = ">= 1.6"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.20"
    }
  }
}

resource "azurerm_virtual_network" "hub" {
  name                = "vnet-${var.prefix}-hub"
  location            = var.location
  resource_group_name = var.hub_resource_group_name
  address_space       = [var.hub_cidr]
  tags                = var.tags
}

resource "azurerm_subnet" "hub_mgmt" {
  name                 = "snet-mgmt"
  resource_group_name  = var.hub_resource_group_name
  virtual_network_name = azurerm_virtual_network.hub.name
  address_prefixes     = [cidrsubnet(var.hub_cidr, 8, 1)]
}

resource "azurerm_virtual_network" "spoke" {
  name                = "vnet-${var.prefix}-spoke"
  location            = var.location
  resource_group_name = var.spoke_resource_group_name
  address_space       = [var.spoke_cidr]
  tags                = var.tags
}

locals {
  # name => { newbits, netnum, delegation (optional) }
  subnets = {
    aks      = { newbits = 4, netnum = 0, delegation = null }  # /20 for nodes and pods (Azure CNI overlay keeps pods off this range)
    appgw    = { newbits = 8, netnum = 16, delegation = null } # /24, dedicated to Application Gateway
    pe       = { newbits = 8, netnum = 17, delegation = null } # /24, private endpoints only
    postgres = { newbits = 8, netnum = 18, delegation = "Microsoft.DBforPostgreSQL/flexibleServers" }
    func     = { newbits = 8, netnum = 19, delegation = "Microsoft.App/environments" } # Flex Consumption VNet integration
    aca      = { newbits = 7, netnum = 10, delegation = "Microsoft.App/environments" } # /23 for Container Apps
  }
}

resource "azurerm_subnet" "spoke" {
  for_each             = local.subnets
  name                 = "snet-${each.key}"
  resource_group_name  = var.spoke_resource_group_name
  virtual_network_name = azurerm_virtual_network.spoke.name
  address_prefixes     = [cidrsubnet(var.spoke_cidr, each.value.newbits, each.value.netnum)]

  private_endpoint_network_policies = each.key == "pe" ? "Enabled" : "Disabled"

  dynamic "delegation" {
    for_each = each.value.delegation == null ? [] : [each.value.delegation]
    content {
      name = "delegation"
      service_delegation {
        name    = delegation.value
        actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
      }
    }
  }
}

# ---------- Peering ----------

resource "azurerm_virtual_network_peering" "hub_to_spoke" {
  name                      = "peer-hub-to-spoke"
  resource_group_name       = var.hub_resource_group_name
  virtual_network_name      = azurerm_virtual_network.hub.name
  remote_virtual_network_id = azurerm_virtual_network.spoke.id
  allow_forwarded_traffic   = true
}

resource "azurerm_virtual_network_peering" "spoke_to_hub" {
  name                      = "peer-spoke-to-hub"
  resource_group_name       = var.spoke_resource_group_name
  virtual_network_name      = azurerm_virtual_network.spoke.name
  remote_virtual_network_id = azurerm_virtual_network.hub.id
  allow_forwarded_traffic   = true
}

# ---------- NSGs ----------

resource "azurerm_network_security_group" "aks" {
  name                = "nsg-${var.prefix}-default"
  location            = var.location
  resource_group_name = var.spoke_resource_group_name
  tags                = var.tags
}

resource "azurerm_network_security_group" "pe" {
  name                = "nsg-${var.prefix}-pe"
  location            = var.location
  resource_group_name = var.spoke_resource_group_name
  tags                = var.tags

  security_rule {
    name                       = "allow-vnet-https"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefix      = "VirtualNetwork"
    source_port_range          = "*"
    destination_address_prefix = "VirtualNetwork"
    destination_port_ranges    = ["443", "5671", "5672"]
  }

  security_rule {
    name                       = "deny-all-inbound"
    priority                   = 4096
    direction                  = "Inbound"
    access                     = "Deny"
    protocol                   = "*"
    source_address_prefix      = "*"
    source_port_range          = "*"
    destination_address_prefix = "*"
    destination_port_range     = "*"
  }
}

resource "azurerm_network_security_group" "appgw" {
  name                = "nsg-${var.prefix}-appgw"
  location            = var.location
  resource_group_name = var.spoke_resource_group_name
  tags                = var.tags

  # Required by Application Gateway v2 for its health probes.
  security_rule {
    name                       = "allow-gateway-manager"
    priority                   = 100
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefix      = "GatewayManager"
    source_port_range          = "*"
    destination_address_prefix = "*"
    destination_port_range     = "65200-65535"
  }

  security_rule {
    name                       = "allow-https-in"
    priority                   = 110
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_address_prefixes    = var.ingress_allowed_cidrs
    source_port_range          = "*"
    destination_address_prefix = "*"
    destination_port_range     = "443"
  }

  security_rule {
    name                       = "allow-azure-lb"
    priority                   = 120
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "*"
    source_address_prefix      = "AzureLoadBalancer"
    source_port_range          = "*"
    destination_address_prefix = "*"
    destination_port_range     = "*"
  }
}

# aks, postgres, func and aca share the default NSG: Azure's built-in rules allow VNet traffic
# and deny the internet. Workload-level isolation inside AKS is done with Cilium network policies.
resource "azurerm_subnet_network_security_group_association" "default" {
  for_each                  = toset(["aks", "postgres", "func", "aca"])
  subnet_id                 = azurerm_subnet.spoke[each.key].id
  network_security_group_id = azurerm_network_security_group.aks.id
}

resource "azurerm_network_security_group" "hub_mgmt" {
  name                = "nsg-${var.prefix}-hub-mgmt"
  location            = var.location
  resource_group_name = var.hub_resource_group_name
  tags                = var.tags
}

resource "azurerm_subnet_network_security_group_association" "hub_mgmt" {
  subnet_id                 = azurerm_subnet.hub_mgmt.id
  network_security_group_id = azurerm_network_security_group.hub_mgmt.id
}

resource "azurerm_subnet_network_security_group_association" "pe" {
  subnet_id                 = azurerm_subnet.spoke["pe"].id
  network_security_group_id = azurerm_network_security_group.pe.id
}

resource "azurerm_subnet_network_security_group_association" "appgw" {
  subnet_id                 = azurerm_subnet.spoke["appgw"].id
  network_security_group_id = azurerm_network_security_group.appgw.id
}

# ---------- Private DNS (in the hub, linked to both VNets) ----------

locals {
  dns_zones = {
    keyvault   = "privatelink.vaultcore.azure.net"
    servicebus = "privatelink.servicebus.windows.net"
    blob       = "privatelink.blob.core.windows.net"
    postgres   = "${var.prefix}.private.postgres.database.azure.com"
  }
  dns_links = { for pair in setproduct(keys(local.dns_zones), ["hub", "spoke"]) : "${pair[0]}-${pair[1]}" => { zone = pair[0], vnet = pair[1] } }
}

resource "azurerm_private_dns_zone" "this" {
  for_each            = local.dns_zones
  name                = each.value
  resource_group_name = var.hub_resource_group_name
  tags                = var.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "this" {
  for_each              = local.dns_links
  name                  = "link-${each.key}"
  resource_group_name   = var.hub_resource_group_name
  private_dns_zone_name = azurerm_private_dns_zone.this[each.value.zone].name
  virtual_network_id    = each.value.vnet == "hub" ? azurerm_virtual_network.hub.id : azurerm_virtual_network.spoke.id
  registration_enabled  = false
  tags                  = var.tags
}

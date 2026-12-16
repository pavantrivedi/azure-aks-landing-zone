variable "prefix" { type = string }
variable "location" { type = string }
variable "hub_resource_group_name" { type = string }
variable "spoke_resource_group_name" { type = string }
variable "hub_cidr" { type = string }
variable "spoke_cidr" { type = string }
variable "tags" { type = map(string) }

variable "ingress_allowed_cidrs" {
  description = "Source ranges allowed to reach Application Gateway on 443. Put Front Door's service tag or your office range here for production."
  type        = list(string)
}

output "spoke_vnet_id" { value = azurerm_virtual_network.spoke.id }
output "hub_vnet_id" { value = azurerm_virtual_network.hub.id }
output "subnet_ids" { value = { for k, s in azurerm_subnet.spoke : k => s.id } }
output "private_dns_zone_ids" { value = { for k, z in azurerm_private_dns_zone.this : k => z.id } }


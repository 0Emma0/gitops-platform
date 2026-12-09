output "vnet_id" {
  description = "VNet ID."
  value       = azurerm_virtual_network.this.id
}

output "vnet_name" {
  description = "VNet name."
  value       = azurerm_virtual_network.this.name
}

output "subnet_ids" {
  description = "Subnet IDs keyed by short name (e.g. web, data, aks)."
  value       = { for k, s in azurerm_subnet.this : k => s.id }
}

output "nat_gateway_id" {
  description = "NAT Gateway ID, or null when no subnet uses it."
  value       = local.nat_enabled ? azurerm_nat_gateway.this[0].id : null
}

output "nat_egress_ip" {
  description = "Public egress IP of the NAT Gateway (for allow-lists), or null."
  value       = local.nat_enabled ? azurerm_public_ip.nat[0].ip_address : null
}

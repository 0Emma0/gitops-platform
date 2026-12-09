output "resource_group_name" {
  description = "Core resource group."
  value       = azurerm_resource_group.core.name
}

output "vnet_name" {
  description = "VNet name."
  value       = module.network.vnet_name
}

output "subnet_ids" {
  description = "Subnet IDs, used by the AKS module."
  value       = module.network.subnet_ids
}

output "nat_gateway_id" {
  description = "NAT Gateway ID, used by the AKS module."
  value       = module.network.nat_gateway_id
}

output "nat_egress_ip" {
  description = "Public egress IP for allow-lists."
  value       = module.network.nat_egress_ip
}

output "resource_group_name" {
  description = "Core resource group."
  value       = azurerm_resource_group.core.name
}

output "vnet_name" {
  description = "VNet name."
  value       = module.network.vnet_name
}

output "subnet_ids" {
  description = "Subnet IDs, used by tomorrow's AKS module."
  value       = module.network.subnet_ids
}

output "resource_group_name" {
  description = "Foundation resource group."
  value       = azurerm_resource_group.foundation.name
}

output "key_vault_id" {
  description = "Key Vault ID (Workload Identity / External Secrets)."
  value       = azurerm_key_vault.main.id
}

output "log_analytics_workspace_id" {
  description = "Log Analytics workspace ID (AKS monitoring)."
  value       = azurerm_log_analytics_workspace.main.id
}

output "aks_identity_ids" {
  description = "Resource IDs of the AKS user-assigned identities, by role."
  value       = { for k, v in azurerm_user_assigned_identity.aks : k => v.id }
}

output "aks_identity_principal_ids" {
  description = "Principal (object) IDs of the AKS identities, for role assignments."
  value       = { for k, v in azurerm_user_assigned_identity.aks : k => v.principal_id }
}

output "backup_storage_account_id" {
  description = "Backup storage account ID (Velero)."
  value       = azurerm_storage_account.backup.id
}

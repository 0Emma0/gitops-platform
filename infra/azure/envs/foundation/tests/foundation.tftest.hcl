# Security baseline of the permanent foundation, as tests: weakening any control
# (keys, purge protection, local auth, lock, tags) fails CI before it reaches Azure.
# Mocked provider: no credentials, no cost.
# Run: terraform init -backend=false && terraform test

mock_provider "azurerm" {
  # Mocks return random strings; the vault's tenant_id is validated as a UUID.
  mock_data "azurerm_client_config" {
    defaults = {
      tenant_id = "00000000-0000-0000-0000-000000000000"
    }
  }
}

variables {
  subscription_id = "00000000-0000-0000-0000-000000000000"
}

run "key_vault_baseline" {
  command = plan

  assert {
    condition     = azurerm_key_vault.main.rbac_authorization_enabled && azurerm_key_vault.main.purge_protection_enabled
    error_message = "Key Vault must use Azure RBAC and have purge protection."
  }
}

run "log_analytics_baseline" {
  command = plan

  assert {
    condition     = azurerm_log_analytics_workspace.main.local_authentication_enabled == false
    error_message = "Log Analytics must not accept shared-key authentication."
  }

  assert {
    condition     = azurerm_log_analytics_workspace.main.daily_quota_gb > 0
    error_message = "Log Analytics must have a daily ingestion cap."
  }
}

run "backup_storage_is_identity_only" {
  command = plan

  assert {
    condition = (
      azurerm_storage_account.backup.shared_access_key_enabled == false &&
      azurerm_storage_account.backup.local_user_enabled == false &&
      azurerm_storage_account.backup.allow_nested_items_to_be_public == false &&
      azurerm_storage_account.backup.cross_tenant_replication_enabled == false
    )
    error_message = "Backup storage must reject keys, SFTP local users, anonymous access and cross-tenant replication."
  }

  assert {
    condition     = azurerm_storage_account.backup.min_tls_version == "TLS1_2" && azurerm_storage_account.backup.infrastructure_encryption_enabled
    error_message = "Backup storage must require TLS 1.2 and use infrastructure encryption."
  }
}

run "foundation_is_locked" {
  command = plan

  assert {
    condition     = azurerm_management_lock.foundation.lock_level == "CanNotDelete"
    error_message = "The foundation resource group must carry a CanNotDelete lock."
  }
}

run "required_tags_everywhere" {
  command = plan

  assert {
    condition = alltrue([
      for tags in concat(
        [azurerm_resource_group.foundation.tags, azurerm_key_vault.main.tags,
        azurerm_log_analytics_workspace.main.tags, azurerm_storage_account.backup.tags],
        [for i in azurerm_user_assigned_identity.aks : i.tags],
      ) :
      length(setsubtract(["owner", "team", "service", "env", "lifecycle", "cost-center", "data-classification", "managed-by", "repo"], keys(tags))) == 0
    ])
    error_message = "Every taggable resource must carry the nine required tags."
  }
}

run "rejects_uncapped_log_ingestion" {
  command = plan

  variables {
    log_daily_quota_gb = 5
  }

  expect_failures = [var.log_daily_quota_gb]
}

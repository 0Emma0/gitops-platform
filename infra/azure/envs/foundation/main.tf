# Foundation: the few resources that outlive every cluster (ADR-0005, variant B).
# Separate root module and state from envs/lab, so `terraform destroy` there can
# never reach them. Cost when idle: < USD 1/month.

data "azurerm_client_config" "current" {}

locals {
  name = "plat-${var.env}-eus2"

  # Globally unique names (Key Vault, storage) need a suffix. Derived from the
  # subscription ID so it is stable across runs without a random provider and
  # reveals nothing about the subscription.
  suffix = substr(sha1(var.subscription_id), 0, 5)

  tags = {
    owner               = var.owner
    team                = "platform"
    service             = "foundation"
    env                 = var.env
    lifecycle           = "permanent"
    cost-center         = "lab"
    data-classification = "internal"
    managed-by          = "terraform"
    repo                = "gitops-platform"
  }
}

resource "azurerm_resource_group" "foundation" {
  name     = "rg-plat-foundation-${var.env}-eus2"
  location = var.location
  tags     = local.tags
}

# Deleting anything here requires removing the lock first: a deliberate, visible step.
resource "azurerm_management_lock" "foundation" {
  name       = "lock-foundation-cannot-delete"
  scope      = azurerm_resource_group.foundation.id
  lock_level = "CanNotDelete"
  notes      = "Permanent foundation: Key Vault, logs, identities and backups outlive every cluster."
}

# ---- Key Vault -----------------------------------------------------------------
resource "azurerm_key_vault" "main" {
  name                = "kv-${local.name}-${local.suffix}"
  location            = azurerm_resource_group.foundation.location
  resource_group_name = azurerm_resource_group.foundation.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  sku_name            = "standard"

  # Data-plane access through Azure RBAC role assignments, not access policies.
  rbac_authorization_enabled = true

  # Purge protection cannot be turned off once enabled. Retention is the minimum (7 days)
  # so a deliberate teardown does not block the name for 90.
  purge_protection_enabled   = true
  soft_delete_retention_days = 7

  # Exception, documented in ADR-0005: reachable over the public endpoint with Entra ID
  # auth until the private-endpoints phase; then this becomes false.
  public_network_access_enabled = true

  tags = local.tags

  # Second guard after the resource group lock: Terraform refuses to plan its deletion.
  lifecycle {
    prevent_destroy = true
  }
}

# ---- Log Analytics ---------------------------------------------------------------
resource "azurerm_log_analytics_workspace" "main" {
  name                = "log-${local.name}"
  location            = azurerm_resource_group.foundation.location
  resource_group_name = azurerm_resource_group.foundation.name
  sku                 = "PerGB2018"
  retention_in_days   = 30 # included in the ingestion price
  daily_quota_gb      = var.log_daily_quota_gb

  # Ingestion and queries require Entra ID: no workspace shared keys.
  local_authentication_enabled = false

  tags = local.tags
}

# ---- Managed identities (AKS) ------------------------------------------------------
# Created here so their IDs and role assignments survive cluster rebuilds.
resource "azurerm_user_assigned_identity" "aks" {
  for_each = {
    controlplane = "AKS control plane: manages cluster resources (e.g. Network Contributor on snet-aks)."
    kubelet      = "AKS kubelet: pulls images (AcrPull) on behalf of the nodes."
  }

  name                = "id-plat-aks-${each.key}-${var.env}-eus2"
  location            = azurerm_resource_group.foundation.location
  resource_group_name = azurerm_resource_group.foundation.name
  tags                = merge(local.tags, { purpose = each.value })
}

# ---- Backup storage (Velero, later) ---------------------------------------------------
resource "azurerm_storage_account" "backup" {
  name                     = "stplatbkp${var.env}${local.suffix}"
  location                 = azurerm_resource_group.foundation.location
  resource_group_name      = azurerm_resource_group.foundation.name
  account_tier             = "Standard"
  account_replication_type = "LRS" # lab; production: ZRS or GRS per RPO
  min_tls_version          = "TLS1_2"

  # Identity only: no account keys, no SFTP local users, no anonymous access,
  # no cross-tenant copies.
  shared_access_key_enabled        = false
  local_user_enabled               = false
  default_to_oauth_authentication  = true
  allow_nested_items_to_be_public  = false
  cross_tenant_replication_enabled = false

  # Double encryption at rest. Free, and it can only be set at creation.
  infrastructure_encryption_enabled = true

  # Same exception as the Key Vault: public endpoint with Entra ID auth until the
  # private-endpoints phase.
  public_network_access_enabled = true

  blob_properties {
    versioning_enabled = true

    delete_retention_policy {
      days = 7
    }

    container_delete_retention_policy {
      days = 7
    }
  }

  tags = local.tags

  # Second guard after the resource group lock: Terraform refuses to plan its deletion.
  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_storage_container" "velero" {
  name                  = "velero"
  storage_account_id    = azurerm_storage_account.backup.id # management plane: works without keys
  container_access_type = "private"

  # Second guard after the resource group lock: Terraform refuses to plan its deletion.
  lifecycle {
    prevent_destroy = true
  }
}

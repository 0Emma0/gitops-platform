#!/usr/bin/env bash
# One-time: remote state for Terraform (storage account + container + your data-plane role).
# Run once after `az login`. Safe to re-run.
set -euo pipefail

LOCATION="${LOCATION:-eastus2}"
RG="rg-irupe-tfstate-prd-eus2"
# Storage account names are global: change the suffix if it is taken.
SA="${SA:-stirupetfstate$RANDOM}"
CONTAINER="tfstate"

az group create -n "$RG" -l "$LOCATION" \
  --tags owner=emmanuel managed-by=script lifecycle=permanent service=tfstate -o none

az storage account create -n "$SA" -g "$RG" -l "$LOCATION" \
  --sku Standard_LRS --kind StorageV2 \
  --min-tls-version TLS1_2 --allow-blob-public-access false \
  --allow-shared-key-access false -o none

# Terraform uses Entra ID (use_azuread_auth), so your user needs a data-plane role.
ME=$(az ad signed-in-user show --query id -o tsv)
SA_ID=$(az storage account show -n "$SA" -g "$RG" --query id -o tsv)
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$SA_ID" -o none || true

echo "Waiting 60s for the role assignment to propagate..."
sleep 60
az storage container create -n "$CONTAINER" --account-name "$SA" --auth-mode login -o none

# Lock so a destroy of everything else never takes the state with it.
az lock create -n lock-tfstate -g "$RG" --lock-type CanNotDelete -o none

echo
echo "Done. Put this in infra/azure/envs/lab/backend.hcl:"
echo "  resource_group_name  = \"$RG\""
echo "  storage_account_name = \"$SA\""
echo "  container_name       = \"$CONTAINER\""
echo "  key                  = \"lab.tfstate\""
echo "  use_azuread_auth     = true"

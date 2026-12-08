#!/usr/bin/env bash
# One-time bootstrap of the Terraform remote state:
# resource group + storage account + container + your data-plane role + delete lock.
# Run after `az login`. Idempotent: re-running reuses what already exists.
set -euo pipefail

LOCATION="${LOCATION:-eastus2}"
RG="rg-plat-tfstate-prd-eus2"
CONTAINER="tfstate"
OWNER="${OWNER:-platform-team}"

# az on Windows (Git Bash) can return CRLF; strip it so values compare correctly.
az_tsv() { az "$@" -o tsv | tr -d '\r'; }

TAGS=(
  owner="$OWNER" team=platform service=tfstate env=prd lifecycle=permanent
  cost-center=lab data-classification=confidential managed-by=script repo=gitops-platform
)

echo "==> Resource group $RG"
az group create -n "$RG" -l "$LOCATION" --tags "${TAGS[@]}" -o none

# Reuse the existing storage account if there is one; storage names are global,
# so a new one gets a random suffix (or pass SA=<name>).
SA="${SA:-$(az_tsv storage account list -g "$RG" --query "[0].name")}"
if [[ -z "$SA" ]]; then
  SA="stplattfstate$RANDOM"
  if [[ "$(az_tsv storage account check-name -n "$SA" --query nameAvailable)" != "true" ]]; then
    echo "Storage account name $SA is taken; re-run or pass SA=<name>." >&2
    exit 1
  fi
  echo "==> Creating storage account $SA"
  az storage account create -n "$SA" -g "$RG" -l "$LOCATION" \
    --sku Standard_LRS --kind StorageV2 \
    --min-tls-version TLS1_2 --allow-blob-public-access false \
    --allow-shared-key-access false --tags "${TAGS[@]}" -o none
else
  echo "==> Reusing storage account $SA"
fi

# Versioning + soft delete: a corrupted or deleted state file can be recovered.
echo "==> Blob versioning and soft delete (7 days)"
az storage account blob-service-properties update -n "$SA" -g "$RG" \
  --enable-versioning true \
  --enable-delete-retention true --delete-retention-days 7 \
  --enable-container-delete-retention true --container-delete-retention-days 7 -o none

# Terraform uses Entra ID (use_azuread_auth), so your user needs a data-plane role.
ME="$(az_tsv ad signed-in-user show --query id)"
SA_ID="$(az_tsv storage account show -n "$SA" -g "$RG" --query id)"
ROLE="Storage Blob Data Contributor"
if [[ "$(az_tsv role assignment list --assignee "$ME" --role "$ROLE" --scope "$SA_ID" --query 'length(@)')" == "0" ]]; then
  echo "==> Assigning '$ROLE' to the signed-in user"
  az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
    --role "$ROLE" --scope "$SA_ID" -o none
else
  echo "==> '$ROLE' already assigned"
fi

# Role assignments take a while to propagate: retry instead of a fixed sleep.
echo "==> Container $CONTAINER"
for attempt in $(seq 1 12); do
  if az storage container create -n "$CONTAINER" --account-name "$SA" --auth-mode login -o none 2>/dev/null; then
    break
  fi
  if [[ "$attempt" -eq 12 ]]; then
    echo "Could not create the container: check the role assignment and retry." >&2
    exit 1
  fi
  echo "    waiting for the role assignment to propagate ($attempt/12)..."
  sleep 15
done

# Lock so a destroy of everything else never takes the state with it.
echo "==> CanNotDelete lock on $RG"
az lock create -n lock-tfstate -g "$RG" --lock-type CanNotDelete \
  --notes "Terraform state: never delete" -o none

cat <<EOF

Done. Put this in infra/azure/envs/lab/backend.hcl (gitignored):
  resource_group_name  = "$RG"
  storage_account_name = "$SA"
  container_name       = "$CONTAINER"
  key                  = "lab.tfstate"
  use_azuread_auth     = true
EOF

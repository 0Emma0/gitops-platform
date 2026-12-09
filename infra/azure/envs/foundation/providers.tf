terraform {
  required_version = ">= 1.7" # tests use mock providers (1.7+)

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.0"
    }
  }

  # Values come from backend.hcl: terraform init -backend-config=backend.hcl
  backend "azurerm" {}
}

provider "azurerm" {
  features {}
  # azurerm 4.x requires it (or export ARM_SUBSCRIPTION_ID).
  subscription_id = var.subscription_id
  # Locally Terraform authenticates with your `az login` session.
  # Data-plane calls to storage use Entra ID: the accounts have shared keys disabled.
  storage_use_azuread = true
}

locals {
  name = "plat-core-${var.env}-eus2"

  tags = {
    owner               = var.owner
    team                = "platform"
    service             = "core-platform"
    env                 = var.env
    lifecycle           = "ephemeral"
    cost-center         = "lab"
    data-classification = "internal"
    managed-by          = "terraform"
    repo                = "gitops-platform"
  }
}

resource "azurerm_resource_group" "core" {
  name     = "rg-${local.name}"
  location = var.location
  tags     = local.tags
}

module "network" {
  source = "../../modules/network"

  name                = local.name
  resource_group_name = azurerm_resource_group.core.name
  location            = azurerm_resource_group.core.location
  address_space       = ["10.50.0.0/16"]
  tags                = local.tags

  subnets = {
    # Reserved for Windows/IIS workloads. No inbound rules from the Internet:
    # application traffic will arrive through the platform's single entry point
    # (gateway/WAF), and admin access through Bastion or Run Command. Rules are
    # added together with the workload that needs them.
    web = {
      cidr = "10.50.1.0/24"
    }
    data = {
      cidr = "10.50.2.0/24"
      rules = [
        { name = "allow-sql-from-web", priority = 100, port = "1433", source = "10.50.1.0/24" },
      ]
    }
    # AKS nodes (Azure CNI Overlay: pods don't consume these IPs).
    # No subnet NSG: AKS manages the NSG on the node NICs.
    aks = {
      cidr = "10.50.8.0/22"
      nsg  = false
    }
  }
}

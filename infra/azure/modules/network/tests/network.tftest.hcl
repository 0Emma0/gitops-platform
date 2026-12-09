# Unit tests for the network module. They run `terraform plan` against a mocked
# azurerm provider: no Azure credentials, no cost, safe for CI on every push.
# Run: terraform init -backend=false && terraform test

mock_provider "azurerm" {}

variables {
  name                = "plat-test-eus2"
  resource_group_name = "rg-plat-test-eus2"
  location            = "eastus2"
  address_space       = ["10.50.0.0/16"]
  tags                = { env = "test" }

  subnets = {
    web = { cidr = "10.50.1.0/24" }
    data = {
      cidr = "10.50.2.0/24"
      rules = [
        { name = "allow-sql-from-web", priority = 100, port = "1433", source = "10.50.1.0/24" },
        { name = "deny-vnet-inbound", priority = 4000, port = "*", source = "VirtualNetwork", access = "Deny", protocol = "*" },
      ]
    }
    aks = { cidr = "10.50.8.0/22", nsg = false, nat_gateway = true }
  }
}

run "no_subnet_has_implicit_internet_egress" {
  command = plan

  assert {
    condition     = alltrue([for s in azurerm_subnet.this : s.default_outbound_access_enabled == false])
    error_message = "Every subnet must have default outbound access disabled."
  }
}

run "nat_gateway_only_on_subnets_that_opt_in" {
  command = plan

  assert {
    condition     = length(azurerm_nat_gateway.this) == 1 && length(azurerm_public_ip.nat) == 1
    error_message = "Exactly one NAT Gateway and one public IP are expected when a subnet opts in."
  }

  assert {
    condition     = keys(azurerm_subnet_nat_gateway_association.this) == ["aks"]
    error_message = "Only snet-aks may be attached to the NAT Gateway."
  }
}

run "no_nat_gateway_when_no_subnet_needs_it" {
  command = plan

  variables {
    subnets = {
      web = { cidr = "10.50.1.0/24" }
    }
  }

  assert {
    condition     = length(azurerm_nat_gateway.this) == 0 && length(azurerm_public_ip.nat) == 0
    error_message = "No NAT Gateway or public IP may be created (and billed) when no subnet uses it."
  }
}

run "aks_subnet_has_no_nsg" {
  command = plan

  assert {
    condition     = !contains(keys(azurerm_network_security_group.this), "aks")
    error_message = "snet-aks must not get a subnet NSG: AKS manages the NSG on the node NICs."
  }
}

run "data_tier_denies_other_vnet_traffic" {
  command = plan

  assert {
    condition = anytrue([
      for r in azurerm_network_security_group.this["data"].security_rule :
      r.access == "Deny" && r.source_address_prefix == "VirtualNetwork" && r.priority < 65000
    ])
    error_message = "snet-data needs an explicit Deny from VirtualNetwork above AllowVnetInBound (65000)."
  }
}

run "rejects_unknown_rule_access" {
  command = plan

  variables {
    subnets = {
      data = {
        cidr  = "10.50.2.0/24"
        rules = [{ name = "bad", priority = 100, port = "1433", source = "10.50.1.0/24", access = "Permit" }]
      }
    }
  }

  expect_failures = [var.subnets]
}

run "rejects_rules_on_subnet_without_nsg" {
  command = plan

  variables {
    subnets = {
      aks = {
        cidr  = "10.50.8.0/22"
        nsg   = false
        rules = [{ name = "x", priority = 100, port = "443", source = "*" }]
      }
    }
  }

  expect_failures = [var.subnets]
}

run "rejects_invalid_nat_zone" {
  command = plan

  variables {
    nat_gateway_zone = "4"
  }

  expect_failures = [var.nat_gateway_zone]
}

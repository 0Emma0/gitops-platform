locals {
  # Only subnets that opt in get an NSG. AKS subnets opt out: a subnet NSG with only
  # the default rules ends in DenyAllInBound and blocks traffic to LoadBalancer Services.
  # AKS manages its own NSG on the node NICs.
  nsg_subnets = { for k, s in var.subnets : k => s if s.nsg }

  # One NAT Gateway serves every subnet that opts in; none is created otherwise.
  nat_subnets = { for k, s in var.subnets : k => s if s.nat_gateway }
  nat_enabled = length(local.nat_subnets) > 0
}

resource "azurerm_virtual_network" "this" {
  name                = "vnet-${var.name}"
  resource_group_name = var.resource_group_name
  location            = var.location
  address_space       = var.address_space
  tags                = var.tags
}

resource "azurerm_subnet" "this" {
  for_each = var.subnets

  name                 = "snet-${each.key}"
  resource_group_name  = var.resource_group_name
  virtual_network_name = azurerm_virtual_network.this.name
  address_prefixes     = [each.value.cidr]

  # No implicit Internet egress (Azure is retiring default outbound access):
  # a subnet reaches the Internet only through an explicit path such as the NAT Gateway.
  default_outbound_access_enabled = false
}

resource "azurerm_network_security_group" "this" {
  for_each = local.nsg_subnets

  name                = "nsg-${var.name}-${each.key}"
  resource_group_name = var.resource_group_name
  location            = var.location
  tags                = var.tags

  dynamic "security_rule" {
    for_each = each.value.rules
    content {
      name                       = security_rule.value.name
      priority                   = security_rule.value.priority
      direction                  = "Inbound"
      access                     = security_rule.value.access
      protocol                   = security_rule.value.protocol
      source_port_range          = "*"
      destination_port_range     = security_rule.value.port
      source_address_prefix      = security_rule.value.source
      destination_address_prefix = "*"
    }
  }
}

resource "azurerm_subnet_network_security_group_association" "this" {
  for_each = local.nsg_subnets

  subnet_id                 = azurerm_subnet.this[each.key].id
  network_security_group_id = azurerm_network_security_group.this[each.key].id
}

# ---- Egress: NAT Gateway -------------------------------------------------------------
# Predictable outbound IP (allow-listing) and far more SNAT ports than load balancer
# outbound rules. Zonal: if its zone fails, egress from every zone fails with it
# (accepted for the lab, ADR-0005).
resource "azurerm_public_ip" "nat" {
  count = local.nat_enabled ? 1 : 0

  name                = "pip-${var.name}-nat"
  resource_group_name = var.resource_group_name
  location            = var.location
  allocation_method   = "Static"
  sku                 = "Standard"
  zones               = [var.nat_gateway_zone]
  tags                = var.tags
}

resource "azurerm_nat_gateway" "this" {
  count = local.nat_enabled ? 1 : 0

  name                    = "ng-${var.name}"
  resource_group_name     = var.resource_group_name
  location                = var.location
  sku_name                = "Standard"
  zones                   = [var.nat_gateway_zone]
  idle_timeout_in_minutes = 4
  tags                    = var.tags
}

resource "azurerm_nat_gateway_public_ip_association" "this" {
  count = local.nat_enabled ? 1 : 0

  nat_gateway_id       = azurerm_nat_gateway.this[0].id
  public_ip_address_id = azurerm_public_ip.nat[0].id
}

resource "azurerm_subnet_nat_gateway_association" "this" {
  for_each = local.nat_subnets

  subnet_id      = azurerm_subnet.this[each.key].id
  nat_gateway_id = azurerm_nat_gateway.this[0].id
}

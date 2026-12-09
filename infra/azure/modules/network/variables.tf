variable "name" {
  description = "Base name, e.g. plat-core-lab-eus2. Used as vnet-<name>, nsg-<name>-<subnet>."
  type        = string
}

variable "resource_group_name" {
  description = "Resource group where the network lives."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
}

variable "address_space" {
  description = "VNet address space."
  type        = list(string)

  validation {
    condition     = alltrue([for c in var.address_space : can(cidrhost(c, 0))])
    error_message = "Every address_space entry must be a valid CIDR."
  }
}

variable "subnets" {
  description = "Subnets keyed by short name. Subnets with nsg = true (default) get their own NSG with the given inbound allow rules; set nsg = false for AKS subnets. nat_gateway = true sends the subnet's egress through a NAT Gateway."
  type = map(object({
    cidr = string
    nsg  = optional(bool, true)
    # Route this subnet's outbound traffic through the module's NAT Gateway.
    nat_gateway = optional(bool, false)
    rules = optional(list(object({
      name     = string
      priority = number
      port     = string
      source   = string
      access   = optional(string, "Allow")
      protocol = optional(string, "Tcp")
    })), [])
  }))

  validation {
    condition     = alltrue([for s in values(var.subnets) : can(cidrhost(s.cidr, 0))])
    error_message = "Every subnet cidr must be a valid CIDR."
  }

  validation {
    condition     = alltrue([for s in values(var.subnets) : s.nsg || length(s.rules) == 0])
    error_message = "A subnet with nsg = false cannot declare rules."
  }

  validation {
    condition     = alltrue(flatten([for s in values(var.subnets) : [for r in s.rules : r.priority >= 100 && r.priority <= 4096]]))
    error_message = "NSG rule priorities must be between 100 and 4096."
  }

  validation {
    condition = alltrue(flatten([for s in values(var.subnets) : [
      for r in s.rules : contains(["Allow", "Deny"], r.access) && contains(["Tcp", "Udp", "Icmp", "*"], r.protocol)
    ]]))
    error_message = "NSG rule access must be Allow or Deny; protocol must be Tcp, Udp, Icmp or *."
  }
}

variable "tags" {
  description = "Tags applied to every taggable resource."
  type        = map(string)
}

variable "nat_gateway_zone" {
  description = "Availability zone of the NAT Gateway and its public IP (a NAT Gateway is zonal)."
  type        = string
  default     = "1"

  validation {
    condition     = contains(["1", "2", "3"], var.nat_gateway_zone)
    error_message = "nat_gateway_zone must be \"1\", \"2\" or \"3\"."
  }
}

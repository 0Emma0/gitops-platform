variable "name" {
  description = "Base name, e.g. irupe-core-lab-eus2. Used as vnet-<name>, nsg-<name>-<subnet>."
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
  description = "Subnets keyed by short name. Subnets with nsg = true (default) get their own NSG with the given inbound allow rules; set nsg = false for AKS subnets."
  type = map(object({
    cidr = string
    nsg  = optional(bool, true)
    rules = optional(list(object({
      name     = string
      priority = number
      port     = string
      source   = string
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
}

variable "tags" {
  description = "Tags applied to every taggable resource."
  type        = map(string)
}

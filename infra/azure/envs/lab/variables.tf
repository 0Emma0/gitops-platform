variable "subscription_id" {
  description = "Azure subscription ID (az account show --query id -o tsv)."
  type        = string
}

variable "location" {
  description = "Azure region."
  type        = string
  default     = "eastus2"
}

variable "env" {
  description = "Environment name."
  type        = string
  default     = "lab"
}

variable "owner" {
  description = "Owner tag."
  type        = string
  default     = "emmanuel"
}

variable "my_ip" {
  description = "Your public IP in CIDR form, e.g. 181.1.2.3/32 (curl -s ifconfig.me)."
  type        = string

  validation {
    condition     = can(cidrhost(var.my_ip, 0)) && endswith(var.my_ip, "/32")
    error_message = "my_ip must be a single address in /32 form."
  }
}

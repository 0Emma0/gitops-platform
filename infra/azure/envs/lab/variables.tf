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
  description = "Owner tag: the accountable team, not an individual."
  type        = string
  default     = "platform-team"
}

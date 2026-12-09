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

variable "log_daily_quota_gb" {
  description = "Log Analytics daily ingestion cap in GB. Bounds the worst-case bill on days the cluster runs."
  type        = number
  default     = 0.2

  validation {
    condition     = var.log_daily_quota_gb > 0 && var.log_daily_quota_gb <= 1
    error_message = "Keep the lab cap between 0 and 1 GB/day: above that, one noisy day can consume the monthly budget."
  }
}

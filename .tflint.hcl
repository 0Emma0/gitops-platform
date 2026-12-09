# TFLint: Terraform language rules plus the Azure ruleset (invalid SKUs, VM sizes,
# deprecated arguments). Run from each Terraform directory with
# `tflint --init && tflint --config "$(git rev-parse --show-toplevel)/.tflint.hcl"`.
config {
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}

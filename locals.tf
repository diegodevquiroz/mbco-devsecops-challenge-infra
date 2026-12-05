resource "random_string" "suffix" {
  length  = 6
  upper   = false
  special = false
  numeric = true
}

locals {
  suffix = random_string.suffix.result

  acr_name = "${var.acr_prefix}${local.suffix}"

  vnet_name = "vnet-mbco-reto"

  aks_subnet_name = "snet-aks"

  dns_prefix = "aksmbco${local.suffix}"
}
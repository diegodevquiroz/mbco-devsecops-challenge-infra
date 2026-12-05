# State remoto en Azure Storage con autenticación Entra ID (OIDC), sin access keys.
# Valores del storage: -backend-config en el pipeline (ver bootstrap/bootstrap.sh).
terraform {
  backend "azurerm" {
    container_name   = "tfstate"
    key              = "mbco-reto/aks.tfstate"
    use_oidc         = true
    use_azuread_auth = true
  }
}

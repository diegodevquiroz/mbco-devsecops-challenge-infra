# La suscripción se toma de ARM_SUBSCRIPTION_ID (pipeline: variable AZURE_SUBSCRIPTION_ID, autenticación OIDC).
provider "azurerm" {
  features {}
}

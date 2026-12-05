output "resource_group_name" {
  description = "Azure Resource Group"
  value       = azurerm_resource_group.main.name
}

output "aks_name" {
  description = "AKS Cluster Name"
  value       = azurerm_kubernetes_cluster.main.name
}

output "aks_fqdn" {
  description = "AKS API Server FQDN"
  value       = azurerm_kubernetes_cluster.main.fqdn
}

output "acr_name" {
  description = "Azure Container Registry Name"
  value       = azurerm_container_registry.main.name
}

output "acr_login_server" {
  description = "ACR Login Server"
  value       = azurerm_container_registry.main.login_server
}

output "aks_oidc_issuer_url" {
  description = "AKS OIDC Issuer URL"
  value       = azurerm_kubernetes_cluster.main.oidc_issuer_url
}

output "aks_kubelet_identity_object_id" {
  description = "AKS Kubelet Identity Object ID"
  value       = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
}
output "app_namespace" {
  description = "Namespace de la aplicación"
  value       = var.app_namespace
}

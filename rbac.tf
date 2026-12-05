# Permisos de mínimo privilegio sobre ACR y AKS. Una identidad OIDC por etapa (ver bootstrap/bootstrap.sh):
#   infra   (identidad que ejecuta Terraform): administra el clúster para el bootstrap (Ingress NGINX, namespace).
#   release (subject ref:refs/heads/main):     solo publica imágenes en ACR.
#   deploy  (subject environment:production):  solo obtiene el kubeconfig y escribe en su namespace.

resource "azurerm_role_assignment" "infra_aks_cluster_admin" {
  scope                = azurerm_kubernetes_cluster.main.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "release_acr_push" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPush"
  principal_id         = var.release_principal_object_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "release_acr_reader" {
  # az acr login lee los metadatos del registry (Microsoft.ContainerRegistry/registries/read).
  scope                = azurerm_container_registry.main.id
  role_definition_name = "Reader"
  principal_id         = var.release_principal_object_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "deploy_aks_cluster_user" {
  # Solo permite obtener el kubeconfig; los permisos dentro del clúster los da el rol RBAC Writer.
  scope                = azurerm_kubernetes_cluster.main.id
  role_definition_name = "Azure Kubernetes Service Cluster User Role"
  principal_id         = var.deploy_principal_object_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "deploy_aks_namespace_writer" {
  scope                = "${azurerm_kubernetes_cluster.main.id}/namespaces/${var.app_namespace}"
  role_definition_name = "Azure Kubernetes Service RBAC Writer"
  principal_id         = var.deploy_principal_object_id
  principal_type       = "ServicePrincipal"
}

# Administradores humanos opcionales (troubleshooting con kubelogin).
resource "azurerm_role_assignment" "human_aks_cluster_admin" {
  for_each             = toset(var.cluster_admin_object_ids)
  scope                = azurerm_kubernetes_cluster.main.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = each.value
}

resource "azurerm_role_assignment" "human_aks_cluster_user" {
  for_each             = toset(var.cluster_admin_object_ids)
  scope                = azurerm_kubernetes_cluster.main.id
  role_definition_name = "Azure Kubernetes Service Cluster User Role"
  principal_id         = each.value
}

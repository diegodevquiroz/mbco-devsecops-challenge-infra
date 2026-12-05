resource "azurerm_container_registry" "main" {
  #checkov:skip=CKV_AZURE_139:Acceso público necesario: los runners hospedados de GitHub publican la imagen (autenticación solo Entra ID, admin deshabilitado).
  #checkov:skip=CKV_AZURE_163:Defender for Containers tiene costo; el escaneo de imágenes lo hace el gate de Trivy antes del push.
  #checkov:skip=CKV_AZURE_164:Content trust requiere SKU Premium (fuera del alcance del reto).
  #checkov:skip=CKV_AZURE_165:Geo-replicación requiere SKU Premium; despliegue en una sola región.
  #checkov:skip=CKV_AZURE_166:Cuarentena requiere SKU Premium; el gate de Trivy impide publicar imágenes vulnerables.
  #checkov:skip=CKV_AZURE_167:Retention policy requiere SKU Premium.
  #checkov:skip=CKV_AZURE_233:Zone redundancy requiere SKU Premium.
  #checkov:skip=CKV_AZURE_237:Dedicated data endpoints requieren SKU Premium.
  name                = local.acr_name
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location

  sku           = "Basic"
  admin_enabled = false

  public_network_access_enabled = true

  tags = var.tags
}

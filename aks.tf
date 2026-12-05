resource "azurerm_kubernetes_cluster" "main" {
  #checkov:skip=CKV_AZURE_115:El reto pide AKS público; los runners hospedados de GitHub acceden al API server.
  #checkov:skip=CKV_AZURE_6:Los runners hospedados de GitHub no tienen IPs fijas; el acceso se protege con Entra ID + Azure RBAC y cuentas locales deshabilitadas.
  #checkov:skip=CKV_AZURE_170:SKU Paid (SLA) tiene costo; clúster de laboratorio.
  #checkov:skip=CKV_AZURE_117:Disk Encryption Set requiere Key Vault y CMK (fuera del alcance); los discos usan cifrado de plataforma.
  #checkov:skip=CKV_AZURE_227:Encryption at host requiere registrar la feature en la suscripción.
  #checkov:skip=CKV_AZURE_226:Standard_D2s_v5 no tiene disco temporal local para OS efímero.
  #checkov:skip=CKV_AZURE_232:Un único node pool por costo; aplicación y add-ons comparten nodos.
  #checkov:skip=CKV_AZURE_172:Secrets Store CSI Driver no se usa (la aplicación no consume secretos).
  #checkov:skip=CKV_AZURE_4:Container Insights / Log Analytics tiene costo; los logs de troubleshooting se capturan en el pipeline.
  name                = var.cluster_name
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  dns_prefix = local.dns_prefix

  sku_tier = "Free"

  kubernetes_version = null

  automatic_upgrade_channel = "patch"

  # Autenticación solo con Entra ID y autorización con Azure RBAC (sin cuentas locales ni kubeconfig admin).
  local_account_disabled            = true
  role_based_access_control_enabled = true

  azure_active_directory_role_based_access_control {
    azure_rbac_enabled = true
    tenant_id          = data.azurerm_client_config.current.tenant_id
  }

  azure_policy_enabled = true

  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  identity {
    type = "SystemAssigned"
  }

  node_provisioning_profile {
    mode = "Manual"
  }

  default_node_pool {
    name = "system"

    node_count = var.node_count

    vm_size = var.node_vm_size

    type = "VirtualMachineScaleSets"

    vnet_subnet_id = azurerm_subnet.aks.id

    os_disk_size_gb = 64

    max_pods = 50

    only_critical_addons_enabled = false

    tags = var.tags
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"

    pod_cidr = "10.244.0.0/16"

    service_cidr = "10.2.0.0/16"

    dns_service_ip = "10.2.0.10"

    load_balancer_sku = "standard"

    outbound_type = "loadBalancer"
  }

  tags = var.tags

  depends_on = [
    azurerm_subnet.aks
  ]
}

resource "azurerm_role_assignment" "aks_acr_pull" {
  scope = azurerm_container_registry.main.id

  role_definition_name = "AcrPull"

  principal_id = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id

  principal_type = "ServicePrincipal"
}

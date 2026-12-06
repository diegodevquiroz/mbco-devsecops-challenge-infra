
# -----------------------------------------------------------------------------
# Virtual Network
# -----------------------------------------------------------------------------

resource "azurerm_virtual_network" "main" {
  name                = local.vnet_name
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  address_space = var.vnet_address_space

  tags = var.tags
}

# -----------------------------------------------------------------------------
# Network Security Group - AKS
# -----------------------------------------------------------------------------

resource "azurerm_network_security_group" "aks" {
  name                = "nsg-aks"
  location            = azurerm_resource_group.main.location
  resource_group_name = azurerm_resource_group.main.name

  tags = var.tags
}

# El NSG de la subnet se evalúa además del NSG de nodos que gestiona AKS: sin esta regla, DenyAllInBound
# bloquea el LoadBalancer de Ingress NGINX. Solo HTTP/HTTPS; los nodos no tienen IP pública, así que el único
# destino alcanzable desde Internet es el frontend del LoadBalancer.
resource "azurerm_network_security_rule" "ingress_http" {
  #checkov:skip=CKV_AZURE_160:Ingress público por diseño del reto (HTTP para la validación E2E con curl); sin dominio ni TLS válido.
  name                        = "AllowIngressHttpInbound"
  priority                    = 100
  direction                   = "Inbound"
  access                      = "Allow"
  protocol                    = "Tcp"
  source_port_range           = "*"
  destination_port_ranges     = ["80", "443"]
  source_address_prefix       = "Internet"
  destination_address_prefix  = "*"
  resource_group_name         = azurerm_resource_group.main.name
  network_security_group_name = azurerm_network_security_group.aks.name
}

# -----------------------------------------------------------------------------
# AKS Subnet
# -----------------------------------------------------------------------------

resource "azurerm_subnet" "aks" {
  name                 = local.aks_subnet_name
  resource_group_name  = azurerm_resource_group.main.name
  virtual_network_name = azurerm_virtual_network.main.name

  address_prefixes = var.aks_subnet_prefix
}

# -----------------------------------------------------------------------------
# NSG Association - AKS Subnet
# -----------------------------------------------------------------------------

resource "azurerm_subnet_network_security_group_association" "aks" {
  subnet_id                 = azurerm_subnet.aks.id
  network_security_group_id = azurerm_network_security_group.aks.id
}

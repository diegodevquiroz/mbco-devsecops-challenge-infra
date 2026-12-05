variable "location" {
  description = "Azure region"
  type        = string
  default     = "brazilsouth"
}

variable "resource_group_name" {
  description = "Main Resource Group"
  type        = string
  default     = "rg-mbco-reto"
}

variable "cluster_name" {
  description = "AKS cluster name"
  type        = string
  default     = "aks-mbco-reto"
}

variable "acr_prefix" {
  description = "ACR name prefix"
  type        = string
  default     = "acrmbcoreto"
}

variable "vnet_address_space" {
  description = "Virtual Network address space"
  type        = list(string)
  default     = ["10.0.0.0/16"]
}

variable "aks_subnet_prefix" {
  description = "AKS subnet address prefix"
  type        = list(string)
  default     = ["10.0.1.0/24"]
}

variable "node_vm_size" {
  description = "AKS node VM size"
  type        = string
  default     = "Standard_D2s_v4"
}

variable "node_count" {
  description = "Initial AKS node count"
  type        = number
  default     = 1
}

variable "app_namespace" {
  description = "Namespace de la aplicación (creado por el bootstrap de AKS)"
  type        = string
  default     = "mbco-reto-ns"
}

variable "release_principal_object_id" {
  description = "Object ID del service principal OIDC de release (AcrPush). Salida de bootstrap.sh"
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.release_principal_object_id))
    error_message = "release_principal_object_id debe ser un GUID (salida de bootstrap/bootstrap.sh)."
  }
}


variable "deploy_principal_object_id" {
  description = "Object ID del service principal OIDC de despliegue (namespace de la app). Salida de bootstrap.sh"
  type        = string

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.deploy_principal_object_id))
    error_message = "deploy_principal_object_id debe ser un GUID (salida de bootstrap/bootstrap.sh)."
  }
}


variable "cluster_admin_object_ids" {
  description = "Object IDs de usuarios o grupos Entra ID con rol de administrador del clúster (troubleshooting)"
  type        = list(string)
  default     = []
}

variable "tags" {
  description = "Azure resource tags"
  type        = map(string)

  default = {
    project     = "mbco-devsecops-challenge"
    environment = "lab"
    managed_by  = "terraform"
    owner       = "devsecops"
  }
}
